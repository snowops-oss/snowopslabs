// SPDX-License-Identifier: Apache-2.0

package cli

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"strings"
	"testing"

	"github.com/snowops-oss/snowopslabs/internal/capacity"
	"github.com/snowops-oss/snowopslabs/internal/config"
	"github.com/snowops-oss/snowopslabs/internal/k8s"
)

// stubInstalled makes the lab answer as if only the named platform
// prerequisites were installed. The registry knows every other name too.
func stubInstalled(t *testing.T, installed ...string) {
	t.Helper()
	saved := prereqInstalled
	t.Cleanup(func() { prereqInstalled = saved })
	have := map[string]bool{}
	for _, p := range installed {
		have[p] = true
	}
	prereqInstalled = func(_ context.Context, pre string) (bool, bool) { return have[pre], true }
}

// stubReachable makes the cluster answer, or not.
func stubReachable(t *testing.T, up bool) {
	t.Helper()
	saved := clusterReachable
	t.Cleanup(func() { clusterReachable = saved })
	clusterReachable = func(context.Context) bool { return up }
}

// stubTerminal makes labctl believe it can ask the user, or not.
func stubTerminal(t *testing.T, tty bool) {
	t.Helper()
	saved := stdinIsTerminal
	t.Cleanup(func() { stdinIsTerminal = saved })
	stdinIsTerminal = func() bool { return tty }
}

func TestNeedsCell(t *testing.T) {
	stubInstalled(t, "ingress")
	full := []string{"ingress", "monitoring/metrics", "monitoring/grafana", "chaos/chaos-mesh"}
	tests := []struct {
		name      string
		prereqs   []string
		reachable bool
		want      string
	}{
		{"what this lab lacks", full, true, "metrics, grafana, chaos-mesh"},
		{"nothing lacking", []string{"ingress"}, true, "ready"},
		{"no prerequisites", nil, true, "ready"},
		{"no cluster lists them all", full, false, "ingress, metrics, grafana, chaos-mesh"},
		{"no cluster and no prerequisites", nil, false, "-"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := needsCell(t.Context(), tt.prereqs, tt.reachable, map[string]bool{}); got != tt.want {
				t.Errorf("needsCell() = %q, want %q", got, tt.want)
			}
		})
	}
}

// A listing asks the cluster about each component once.
func TestMissingPlatform_AsksOncePerComponent(t *testing.T) {
	calls := map[string]int{}
	saved := prereqInstalled
	t.Cleanup(func() { prereqInstalled = saved })
	prereqInstalled = func(_ context.Context, pre string) (bool, bool) {
		calls[pre]++
		return pre == "ingress", pre != "unknown/thing"
	}
	cache := map[string]bool{}
	for range 3 {
		got := missingPlatform(t.Context(), []string{"ingress", "monitoring/metrics", "unknown/thing"}, cache)
		if strings.Join(got, ",") != "monitoring/metrics" {
			t.Fatalf("missingPlatform() = %q, want only monitoring/metrics (an unknown name is not missing)", got)
		}
	}
	for pre, n := range calls {
		if n != 1 {
			t.Errorf("asked about %s %d times, want once", pre, n)
		}
	}
}

func TestNeedsLine(t *testing.T) {
	stubInstalled(t, "ingress")
	tests := []struct {
		name      string
		prereqs   []string
		reachable bool
		want      string
	}{
		{"nothing to add", []string{"ingress"}, true, "ready: this lab has ingress"},
		{"pieces to add", []string{"ingress", "monitoring/metrics"}, true, "metrics (scenario up adds them)"},
		{"no prerequisites", nil, true, "nothing beyond the cluster"},
		{"no cluster", []string{"ingress"}, false, "ingress (the cluster is not answering"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := needsLine(t.Context(), tt.prereqs, tt.reachable); !strings.HasPrefix(got, tt.want) {
				t.Errorf("needsLine() = %q, want it to start %q", got, tt.want)
			}
		})
	}
}

// offerPrereqs asks on a terminal, takes --yes as the answer, and without a
// terminal stops with the command to run first.
func TestOfferPrereqs(t *testing.T) {
	oldCfg, oldReg := cfg, reg
	t.Cleanup(func() { cfg, reg = oldCfg, oldReg })
	cfg, reg = &config.Config{ProjectRoot: t.TempDir()}, nil

	platform := []string{"monitoring/grafana"}
	tests := []struct {
		name        string
		platform    []string
		assumeYes   bool
		terminal    bool
		answer      string
		wantInstall bool
		wantErr     string // "" means no error
		wantAsked   bool
	}{
		{"enter means yes", platform, false, true, "\n", true, "", true},
		{"y means yes", platform, false, true, "y\n", true, "", true},
		{"n means no", platform, false, true, "n\n", false, "labctl scenario up dash --yes", true},
		{"anything else is no", platform, false, true, "later\n", false, "was not started", true},
		{"end of input is no", platform, false, true, "", false, "was not started", true},
		{"--yes does not ask", platform, true, true, "", true, "", false},
		{"--yes without a terminal", platform, true, false, "", true, "", false},
		{"no terminal leads with the command", platform, false, false, "", false, "needs what this lab does not have yet. Add it and start the scenario with:\n  labctl scenario up dash --yes\n", false},
		{"nothing missing", nil, false, true, "", false, "", false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			var out bytes.Buffer
			install, err := offerPrereqs(strings.NewReader(tt.answer), &out, scenarioNeeder("dash"), tt.platform, nil, tt.assumeYes, tt.terminal)
			if install != tt.wantInstall {
				t.Errorf("install = %v, want %v", install, tt.wantInstall)
			}
			switch {
			case tt.wantErr == "" && err != nil:
				t.Errorf("error = %v, want none", err)
			case tt.wantErr != "" && (err == nil || !strings.Contains(err.Error(), tt.wantErr)):
				t.Errorf("error = %v, want it to say %q", err, tt.wantErr)
			}
			if asked := strings.Contains(out.String(), "Add them now? [Y/n]"); asked != tt.wantAsked {
				t.Errorf("asked = %v, want %v:\n%s", asked, tt.wantAsked, out.String())
			}
		})
	}
}

// The question lists each piece in plain words with the memory it adds.
func TestDescribeMissing(t *testing.T) {
	oldReg := reg
	t.Cleanup(func() { reg = oldReg })
	reg = nil
	f := capacity.Footprints{Platform: map[string]int{"chaos/chaos-mesh": 100}, Apps: map[string]int{"go-api": 50}}
	var out bytes.Buffer
	describeMissing(&out, "chaos-engineering", []string{"chaos/chaos-mesh", "monitoring/grafana"}, []string{"go-api"}, f)
	want := "chaos-engineering needs these, which this lab does not have yet:\n" +
		"  Chaos Mesh (chaos/chaos-mesh), about 100 MB\n" +
		"  Grafana (monitoring/grafana)\n" +
		"  the go-api app, built and deployed, about 50 MB\n" +
		"They add about 150 MB to the lab's memory.\n"
	if out.String() != want {
		t.Errorf("got:\n%s\nwant:\n%s", out.String(), want)
	}
}

func TestDescribeMissing_StorageAndBackup(t *testing.T) {
	oldReg := reg
	t.Cleanup(func() { reg = oldReg })
	reg = nil
	var out bytes.Buffer
	describeMissing(&out, "disaster-recovery", []string{"storage/seaweedfs", "backup/velero"}, nil, capacity.Footprints{})
	for _, want := range []string{"  SeaweedFS (storage/seaweedfs)\n", "  Velero (backup/velero)\n"} {
		if !strings.Contains(out.String(), want) {
			t.Errorf("got:\n%s\nwant a line %q", out.String(), want)
		}
	}
}

// dashScenario needs Grafana and nothing else.
const dashScenario = `apiVersion: scenario.snowops.net/v2
name: dash
displayName: Dash
description: Build a dashboard
category: observability
prerequisites:
  platform:
    - monitoring/grafana
components:
  - name: setup
    type: script
    script: setup.sh
checks:
  - name: ok
    type: script
    script: setup.sh
`

// `scenario up` on a lab without what the scenario needs: on a terminal it
// asks and a yes installs and starts it, a no starts nothing; without a
// terminal it stops with the command to run.
func TestScenarioUp_AsksBeforeAddingWhatItNeeds(t *testing.T) {
	tests := []struct {
		name        string
		tty         bool
		answer      string
		flags       []string
		wantErr     string
		wantAsked   bool
		wantInstall bool
	}{
		{"yes on a terminal", true, "y\n", nil, "", true, true},
		{"no on a terminal", true, "n\n", nil, "dash was not started", true, false},
		{"no terminal", false, "", nil, "labctl scenario up dash --yes", false, false},
		{"--yes", false, "", []string{"--yes"}, "", false, true},
		{"--deploy-prereqs", true, "", []string{"--deploy-prereqs"}, "", false, true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			l := newTerminal(t)
			l.Write(t, "scenarios/dash/scenario.yaml", dashScenario)
			l.Write(t, "scenarios/dash/setup.sh", "#!/usr/bin/env bash\necho set up\n")
			l.Write(t, "config/footprints.yaml", "baseline: 1000\nplatform:\n  monitoring/grafana: 150\n")
			stubInstalled(t, "ingress")
			stubTerminal(t, tt.tty)
			l.stdin = tt.answer

			r := l.run(append([]string{"scenario", "up", "dash"}, tt.flags...)...)
			if tt.wantErr == "" && r.err != nil {
				t.Fatalf("scenario up failed: %v\n%s\n%s", r.err, r.stdout, r.stderr)
			}
			if tt.wantErr != "" && (r.err == nil || !strings.Contains(r.stderr, tt.wantErr)) {
				t.Fatalf("error = %v, want it to say %q\n%s", r.err, tt.wantErr, r.stderr)
			}
			asked := strings.Contains(r.stdout, "Add them now? [Y/n]")
			if asked != tt.wantAsked {
				t.Errorf("asked = %v, want %v:\n%s", asked, tt.wantAsked, r.stdout)
			}
			if asked && !strings.Contains(r.stdout, "Grafana (monitoring/grafana), about 150 MB") {
				t.Errorf("the question does not say what is missing and its memory:\n%s", r.stdout)
			}
			if installed := strings.Contains(r.stdout, "installing grafana"); installed != tt.wantInstall {
				t.Errorf("installed Grafana = %v, want %v:\n%s", installed, tt.wantInstall, r.stdout)
			}
			if started := strings.Contains(r.stdout, "set up"); started != tt.wantInstall {
				t.Errorf("scenario started = %v, want %v:\n%s", started, tt.wantInstall, r.stdout)
			}
			if tt.name == "no terminal" && !strings.HasPrefix(strings.TrimPrefix(r.stderr, "Error: "), "scenario dash needs") {
				t.Errorf("the error does not lead with the command to run:\n%s", r.stderr)
			}
		})
	}
}

// The memory check runs before the question: a scenario that cannot fit says
// how big to make Docker, and nothing is asked or installed.
func TestScenarioUp_MemoryCheckComesBeforeTheQuestion(t *testing.T) {
	l := newTerminal(t)
	l.Write(t, "scenarios/dash/scenario.yaml", dashScenario)
	l.Write(t, "scenarios/dash/setup.sh", "#!/usr/bin/env bash\necho set up\n")
	l.Write(t, "config/footprints.yaml", "baseline: 60000\n")
	stubInstalled(t, "ingress")
	stubTerminal(t, true)
	l.stdin = "y\n"

	r := l.run("scenario", "up", "dash")
	if r.err == nil || !strings.Contains(r.stderr, "Give Docker") {
		t.Fatalf("want the memory refusal, got err=%v\n%s\n%s", r.err, r.stdout, r.stderr)
	}
	if strings.Contains(r.stdout, "Add them now?") || strings.Contains(r.stdout, "installing grafana") {
		t.Errorf("asked or installed before the memory check refused:\n%s", r.stdout)
	}
}

// scenario list shows what each scenario needs that the lab lacks, or every
// prerequisite when the cluster is not answering.
func TestScenarioList_NeedsColumn(t *testing.T) {
	for _, tt := range []struct {
		name      string
		reachable bool
		want      []string
	}{
		{"cluster answering", true, []string{"NEEDS", "grafana", "ready", "asks before adding it"}},
		{"cluster down", false, []string{"NEEDS", "grafana", "-", "the cluster is not answering"}},
	} {
		t.Run(tt.name, func(t *testing.T) {
			l := newTerminal(t)
			l.Write(t, "scenarios/dash/scenario.yaml", dashScenario)
			stubInstalled(t, "ingress")
			stubReachable(t, tt.reachable)
			r := l.mustRun("scenario", "list")
			for _, w := range tt.want {
				if !strings.Contains(strings.ToLower(r.stdout), strings.ToLower(w)) {
					t.Errorf("scenario list does not show %q:\n%s", w, r.stdout)
				}
			}
			if strings.Contains(r.stdout, "SOURCE") || strings.Contains(r.stdout, " repo ") {
				t.Errorf("scenario list still has the SOURCE column:\n%s", r.stdout)
			}
		})
	}
}

// show is info under another name, and both lead with what the scenario
// needs.
func TestScenarioShow_IsInfoWithANeedsLine(t *testing.T) {
	l := newTerminal(t)
	l.Write(t, "scenarios/dash/scenario.yaml", dashScenario)
	stubInstalled(t, "ingress")
	stubReachable(t, true)
	show := l.mustRun("scenario", "show", "dash")
	info := l.mustRun("scenario", "info", "dash")
	if show.stdout != info.stdout {
		t.Errorf("show and info differ:\n%s\n---\n%s", show.stdout, info.stdout)
	}
	if !strings.Contains(show.stdout, "Needs:       grafana (scenario up adds them)") {
		t.Errorf("info has no Needs line:\n%s", show.stdout)
	}
	if strings.Index(show.stdout, "Needs:") > strings.Index(show.stdout, "Components") {
		t.Errorf("the Needs line is not near the top:\n%s", show.stdout)
	}
}

// An unreachable cluster's error says how to start Docker, as doctor does.
func TestWithClusterAdvice_IncludesTheDockerStartHint(t *testing.T) {
	saved := dockerStartHint
	t.Cleanup(func() { dockerStartHint = saved })
	dockerStartHint = func() string { return "open -a Docker" }

	err := withClusterAdvice(fmt.Errorf("%w (connection refused)", k8s.ErrUnreachable))
	for _, want := range []string{"start it with: open -a Docker", "labctl status", "labctl start"} {
		if !strings.Contains(err.Error(), want) {
			t.Errorf("advice does not say %q:\n%v", want, err)
		}
	}
	other := errors.New("something else")
	if got := withClusterAdvice(other); got.Error() != other.Error() {
		t.Errorf("another error was changed: %v", got)
	}
}
