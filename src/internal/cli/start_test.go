// SPDX-License-Identifier: Apache-2.0

package cli

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/snowops-oss/snowopslabs/internal/labtest"
)

// addStartFault copies the fixture's fault under another name, with its own
// display name and description, so a test can start it.
func addStartFault(t *testing.T, l *terminal, name, display, description string) {
	t.Helper()
	fault := readFixture(t, l, "incidents/"+labtest.Fault+"/fault.yaml")
	fault = strings.ReplaceAll(fault, "name: "+labtest.Fault, "name: "+name)
	fault = strings.ReplaceAll(fault, `displayName: "Demo fault"`, `displayName: "`+display+`"`)
	fault = strings.ReplaceAll(fault, `description: "{{.WorkloadName}} is broken"`, `description: "`+description+`"`)
	l.Write(t, "incidents/"+name+"/fault.yaml", fault)
	for _, f := range []string{"inject.sh", "resolve.sh", "checks/resolved.sh", "hints.md", "solution.md"} {
		l.Write(t, "incidents/"+name+"/"+f, readFixture(t, l, "incidents/"+labtest.Fault+"/"+f))
	}
}

// labNotRunning makes the cluster refuse until the runtime's up script has run.
func labNotRunning(t *testing.T, l *terminal) {
	t.Helper()
	if err := os.Rename(filepath.Join(l.Bin, "kubectl"), filepath.Join(l.Bin, "kubectl.healthy")); err != nil {
		t.Fatal(err)
	}
	up := filepath.Join(l.Root, "CLUSTER_UP")
	l.Stub(t, "kubectl", "#!/bin/sh\ncase \"$*\" in *readyz*) [ -f '"+up+"' ] || { echo 'connection refused' >&2; exit 1; } ;; esac\nexec \"$(dirname \"$0\")/kubectl.healthy\" \"$@\"\n")
	l.Write(t, "runtimes/k3d/up.sh", "#!/usr/bin/env bash\nset -eu\ntouch '"+up+"'\necho cluster up\n")
}

// `labctl start` with no fault gives the default one: the four steps in order,
// then the brief with the fault's name and description filled in.
func TestStart_DefaultFault(t *testing.T) {
	l := newTerminal(t)
	addStartFault(t, l, defaultStartFault, "CrashLoop: demo", "demo-app keeps restarting")

	r := l.mustRun("start")
	at := 0
	for _, want := range []string{
		"Step 1 of 4:", "The lab is already running", "Step 2 of 4:", "Step 3 of 4:", "Step 4 of 4:",
		"Your first incident: CrashLoop: demo\n  demo-app keeps restarting\n",
		"Find out why and fix it, with kubectl, the way you would at work.\n" +
			"  labctl incident hint      a hint when you are stuck (they get more specific)\n" +
			"  labctl incident status    checks whether your fix worked\n" +
			"  labctl ui                 the same incident in your browser, with the guide\n" +
			"  labctl incident resolve   gives up and puts the app back\n",
	} {
		i := strings.Index(r.stdout[at:], want)
		if i < 0 {
			t.Fatalf("start does not print %q after the previous step:\n%s", want, r.stdout)
		}
		at += i
	}
	if !l.exists("incidents/" + defaultStartFault + "/BROKEN") {
		t.Error("start did not inject the default fault")
	}
	if strings.HasSuffix(strings.TrimSpace(r.stdout), "labctl incident status") {
		t.Error("the brief is not the ending")
	}
}

func TestStart_NamedFault(t *testing.T) {
	l := newTerminal(t)
	addStartFault(t, l, defaultStartFault, "CrashLoop: demo", "never started")

	r := l.mustRun("start", labtest.Fault)
	if !strings.Contains(r.stdout, "Your first incident: Demo fault\n  demo-app is broken\n") {
		t.Errorf("the brief does not describe the named fault:\n%s", r.stdout)
	}
	if !l.exists(faultMarker) || l.exists("incidents/"+defaultStartFault+"/BROKEN") {
		t.Error("start did not inject exactly the named fault")
	}
}

// A fault that does not exist is refused before the cluster is asked anything.
func TestStart_UnknownFaultTouchesNothing(t *testing.T) {
	l := newTerminal(t)

	r := l.run("start", "no-such-fault")
	if r.exitCode() != 1 || !strings.Contains(r.stderr, `fault "no-such-fault" not found`) {
		t.Fatalf("exit %d, stderr %q; want the unknown fault named", r.exitCode(), r.stderr)
	}
	if strings.Contains(r.stdout, "Step 1") {
		t.Errorf("start began before checking the fault:\n%s", r.stdout)
	}
	if calls := strings.Join(l.Calls(t), "\n"); strings.Contains(calls, "readyz") || strings.Contains(calls, "deployment") {
		t.Errorf("start asked the cluster before checking the fault:\n%s", calls)
	}
}

// Only the fault name is accepted.
func TestStart_TakesOnlyAFaultName(t *testing.T) {
	l := newTerminal(t)
	if r := l.run("start", "a", "b"); r.err == nil {
		t.Error("start accepted two arguments")
	}
	if r := l.run("start", "--lean"); r.err == nil {
		t.Error("start accepted a flag")
	}
}

// With no lab, start builds a lean one and does not print init's closing
// hints in the middle: the brief is the ending.
func TestStart_BuildsALeanLabWhenNoneAnswers(t *testing.T) {
	l := newTerminal(t)
	quickWaits(t)
	labNotRunning(t, l)

	r := l.mustRun("start", labtest.Fault)
	for _, want := range []string{"cluster up", "installing traefik", "API server ready; all nodes Ready.", "Your first incident: Demo fault"} {
		if !strings.Contains(r.stdout, want) {
			t.Errorf("start does not print %q:\n%s", want, r.stdout)
		}
	}
	for _, notWant := range []string{"installing prometheus", "installing grafana", "=== Lab is up ===", "Lean lab:", "Next: deploy an app", "already running"} {
		if strings.Contains(r.stdout, notWant) {
			t.Errorf("start printed %q:\n%s", notWant, r.stdout)
		}
	}
	if !l.exists(faultMarker) {
		t.Error("the fault was not injected")
	}
}

// A lab that answers is kept: init does not run.
func TestStart_RunningLabSkipsInit(t *testing.T) {
	l := newTerminal(t)
	r := l.mustRun("start", labtest.Fault)
	if !strings.Contains(r.stdout, "The lab is already running") {
		t.Errorf("start does not say the lab is running:\n%s", r.stdout)
	}
	for _, notWant := range []string{"cluster up", "Setting up tools", "Installing platform"} {
		if strings.Contains(r.stdout, notWant) {
			t.Errorf("start ran init (%q):\n%s", notWant, r.stdout)
		}
	}
}

// A failed init stops start before any app or fault.
func TestStart_StopsWhenTheLabCannotBeBuilt(t *testing.T) {
	l := newTerminal(t)
	labNotRunning(t, l)
	l.Write(t, "runtimes/k3d/up.sh", "#!/usr/bin/env bash\necho 'port 6443 is in use' >&2\nexit 3\n")

	r := l.run("start", labtest.Fault)
	if r.exitCode() != 1 || !strings.Contains(r.stderr, "bringing up the cluster failed") {
		t.Fatalf("exit %d, stderr %q; want init's error", r.exitCode(), r.stderr)
	}
	if strings.Contains(r.stdout, "Step 2") || l.exists(faultMarker) {
		t.Errorf("start went on after the lab failed:\n%s", r.stdout)
	}
}

// Re-running start while its fault is active injects nothing and prints the
// brief again.
func TestStart_SameFaultActiveIsNotInjectedAgain(t *testing.T) {
	l := newTerminal(t)
	l.mustRun("start", labtest.Fault)
	l.remove(faultMarker)

	r := l.mustRun("start", labtest.Fault)
	if l.exists(faultMarker) {
		t.Error("start injected the fault a second time")
	}
	for _, want := range []string{"demo-fault is already active", "Step 4 of 4:", "Your first incident: Demo fault"} {
		if !strings.Contains(r.stdout, want) {
			t.Errorf("start does not print %q:\n%s", want, r.stdout)
		}
	}
}

// A different active incident is never replaced: the error names it and says
// to resolve it.
func TestStart_DifferentFaultActiveIsRefused(t *testing.T) {
	l := newTerminal(t)
	addStartFault(t, l, "other-fault", "Other", "other is broken")
	l.mustRun("incident", "inject", labtest.Fault)

	r := l.run("start", "other-fault")
	if r.exitCode() != 1 {
		t.Fatalf("start over another incident ended with exit %d", r.exitCode())
	}
	for _, want := range []string{labtest.Fault, "labctl incident resolve"} {
		if !strings.Contains(r.stderr, want) {
			t.Errorf("stderr does not say %q:\n%s", want, r.stderr)
		}
	}
	if l.exists("incidents/other-fault/BROKEN") || strings.Contains(r.stdout, "Your first incident") {
		t.Errorf("start injected over the active incident:\n%s", r.stdout)
	}
}

// A silent incident is not named, but still blocks start.
func TestStart_SilentIncidentIsRefusedWithoutItsName(t *testing.T) {
	l := newTerminal(t)
	l.mustRun("incident", "inject", labtest.Fault, "--silent")

	r := l.run("start", labtest.Fault)
	if r.exitCode() != 1 || !strings.Contains(r.stderr, "labctl incident resolve") || !strings.Contains(r.stderr, "not named") {
		t.Errorf("exit %d, stderr %q; want a refusal that does not name the fault", r.exitCode(), r.stderr)
	}
	if strings.Contains(r.stderr, labtest.Fault) {
		t.Errorf("the refusal names the silent fault:\n%s", r.stderr)
	}
}
