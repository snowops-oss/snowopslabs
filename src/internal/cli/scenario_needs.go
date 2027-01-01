// SPDX-License-Identifier: Apache-2.0

package cli

import (
	"context"
	"errors"
	"fmt"
	"io"
	"path"
	"path/filepath"
	"strings"

	"github.com/snowops-oss/snowopslabs/internal/capacity"
	"github.com/snowops-oss/snowopslabs/internal/k8s"
)

// prereqInstalled reports whether a platform prerequisite is installed, and
// whether the registry knows it at all. Tests replace it to stand in for a
// cluster with other components installed.
var prereqInstalled = platformPrereqInstalled

// clusterReachable reports whether the lab's API server answers. Tests
// replace it.
var clusterReachable = func(ctx context.Context) bool { return k8s.Reachable(ctx) == nil }

// missingPlatform is the platform prerequisites, in the order given, that the
// registry knows and the cluster does not have. installed caches answers
// across calls, so one listing asks about each component once; it may be nil.
func missingPlatform(ctx context.Context, prereqs []string, installed map[string]bool) []string {
	missing := []string{}
	for _, pre := range prereqs {
		have, seen := installed[pre]
		if !seen {
			var known bool
			have, known = prereqInstalled(ctx, pre)
			have = have || !known
			if installed != nil {
				installed[pre] = have
			}
		}
		if !have {
			missing = append(missing, pre)
		}
	}
	return missing
}

// shortNames is each platform prerequisite by the last part of its name, as
// in "metrics, grafana, chaos-mesh".
func shortNames(prereqs []string) string {
	names := make([]string, len(prereqs))
	for i, p := range prereqs {
		names[i] = path.Base(p)
	}
	return strings.Join(names, ", ")
}

// needsCell is the NEEDS column of `scenario list`: the platform pieces the
// scenario needs and this lab lacks, "ready" when it lacks none, or, when the
// cluster cannot be asked (reachable is false), every piece it needs.
func needsCell(ctx context.Context, prereqs []string, reachable bool, installed map[string]bool) string {
	if !reachable {
		if len(prereqs) == 0 {
			return "-"
		}
		return shortNames(prereqs)
	}
	missing := missingPlatform(ctx, prereqs, installed)
	if len(missing) == 0 {
		return "ready"
	}
	return shortNames(missing)
}

// needsLine is the Needs: line of `scenario info`.
func needsLine(ctx context.Context, prereqs []string, reachable bool) string {
	switch {
	case len(prereqs) == 0:
		return "nothing beyond the cluster"
	case !reachable:
		return shortNames(prereqs) + " (the cluster is not answering, so it cannot say which are installed)"
	}
	missing := missingPlatform(ctx, prereqs, nil)
	if len(missing) == 0 {
		return "ready: this lab has " + shortNames(prereqs)
	}
	return shortNames(missing) + " (scenario up adds them)"
}

// providerTitles are the names people know platform providers by.
var providerTitles = map[string]string{
	"prometheus":       "Prometheus",
	"grafana":          "Grafana",
	"traefik":          "Traefik",
	"nginx":            "NGINX ingress",
	"chaos-mesh":       "Chaos Mesh",
	"keda":             "KEDA",
	"opencost":         "OpenCost",
	"argocd":           "Argo CD",
	"istio":            "Istio",
	"linkerd":          "Linkerd",
	"kafka":            "Kafka",
	"postgres":         "PostgreSQL",
	"vault":            "Vault",
	"external-secrets": "External Secrets",
	"envoy-gateway":    "Envoy Gateway",
	"loki":             "Loki",
	"tempo":            "Tempo",
	"cilium":           "Cilium",
	"seaweedfs":        "SeaweedFS",
	"velero":           "Velero",
}

// pieceTitle names a platform prerequisite in plain words: the provider that
// would be installed for it, such as "Prometheus" for monitoring/metrics.
func pieceTitle(pre string) string {
	provider := path.Base(pre)
	if reg != nil {
		if _, p, err := resolveTarget(pre); err == nil && p != "" {
			provider = p
		}
	}
	if t, ok := providerTitles[provider]; ok {
		return t
	}
	return provider
}

// pieceTitles joins the plain names of prereqs as "A, B and C".
func pieceTitles(prereqs []string) string {
	titles := make([]string, len(prereqs))
	for i, p := range prereqs {
		titles[i] = pieceTitle(p)
	}
	switch len(titles) {
	case 0:
		return ""
	case 1:
		return titles[0]
	}
	return strings.Join(titles[:len(titles)-1], ", ") + " and " + titles[len(titles)-1]
}

// pieceMiB is a prerequisite's measured memory from config/footprints.yaml,
// by its own name or the provider installed for it, and whether one is known.
func pieceMiB(f capacity.Footprints, pre string) (int, bool) {
	if mib, ok := f.Platform[pre]; ok {
		return mib, true
	}
	if reg != nil {
		if category, provider, err := resolveTarget(pre); err == nil {
			if mib, ok := f.Platform[category+"/"+provider]; ok {
				return mib, true
			}
		}
	}
	return 0, false
}

// labFootprints reads config/footprints.yaml, or none when it cannot.
func labFootprints() capacity.Footprints {
	f, err := capacity.LoadFootprints(filepath.Join(cfg.ProjectRoot, "config", "footprints.yaml"))
	if err != nil {
		return capacity.Footprints{}
	}
	return f
}

// missingApps is the repo apps in apps that are not deployed.
func missingApps(ctx context.Context, apps []string) []string {
	missing := []string{}
	for _, app := range apps {
		if !appExists(app) {
			continue
		}
		if st, _ := k8s.GetAppStatus(ctx, app, appNamespace(app)); st == nil || !st.Deployed {
			missing = append(missing, app)
		}
	}
	return missing
}

// describeMissing writes what a scenario needs that the lab lacks, one piece
// per line with its measured memory, and the total that memory adds.
func describeMissing(out io.Writer, name string, platform, apps []string, f capacity.Footprints) {
	fmt.Fprintf(out, "%s needs these, which this lab does not have yet:\n", name)
	total := 0
	for _, pre := range platform {
		line := fmt.Sprintf("  %s (%s)", pieceTitle(pre), pre)
		if mib, ok := pieceMiB(f, pre); ok {
			line += fmt.Sprintf(", about %d MB", mib)
			total += mib
		}
		fmt.Fprintln(out, line)
	}
	for _, app := range apps {
		line := fmt.Sprintf("  the %s app, built and deployed", app)
		if mib, ok := f.Apps[app]; ok {
			line += fmt.Sprintf(", about %d MB", mib)
			total += mib
		}
		fmt.Fprintln(out, line)
	}
	if total > 0 {
		fmt.Fprintf(out, "They add about %d MB to the lab's memory.\n", total)
	}
}

// needer is something that cannot start until the lab has what it needs: a
// scenario or a challenge. It names the thing and the command that starts it
// with the missing pieces added.
type needer struct {
	kind  string // "scenario" or "challenge"
	name  string
	retry string // the command that adds what is missing and starts it
}

// scenarioNeeder is the scenario `scenario up` is starting.
func scenarioNeeder(name string) needer {
	return needer{kind: "scenario", name: name, retry: "labctl scenario up " + name + " --yes"}
}

// challengeNeeder is the challenge `challenge start` is starting.
func challengeNeeder(name string) needer {
	return needer{kind: "challenge", name: name, retry: "labctl challenge start " + name + " --yes"}
}

// errDeclined is returned when the learner answers no to adding what a
// scenario or challenge needs.
var errDeclined = errors.New("declined")

// declinedError says how to start it later. It matches errDeclined, and reads
// without a "declined:" prefix.
type declinedError struct{ n needer }

func (e declinedError) Error() string {
	return fmt.Sprintf("%s was not started. Add what it needs and start it with:\n  %s", e.n.name, e.n.retry)
}

func (e declinedError) Is(target error) bool { return target == errDeclined }

// confirmAdd asks whether to add what a scenario needs: Enter is yes, end of
// input is no.
func confirmAdd(in io.Reader, out io.Writer) bool {
	fmt.Fprint(out, "Add them now? [Y/n] ")
	return answeredYes(in)
}

// offerPrereqs decides whether `scenario up` or `challenge start` installs
// what n lacks.
// assumeYes (--yes or --deploy-prereqs) installs without asking; on a terminal
// it lists what is missing and asks; otherwise it returns an error that leads
// with the command to run. It returns true when the prerequisites are to be
// installed.
func offerPrereqs(in io.Reader, out io.Writer, n needer, platform, apps []string, assumeYes, terminal bool) (bool, error) {
	if len(platform) == 0 && len(apps) == 0 {
		return assumeYes, nil
	}
	if assumeYes {
		return true, nil
	}
	if !terminal {
		return false, missingPrereqsError(n, platform, apps)
	}
	describeMissing(out, n.name, platform, apps, labFootprints())
	if confirmAdd(in, out) {
		return true, nil
	}
	return false, declinedError{n: n}
}

// missingPrereqsError is the error for a scenario or challenge whose
// prerequisites are missing when labctl cannot ask: the one command first,
// then the pieces one at a time.
func missingPrereqsError(n needer, platform, apps []string) error {
	var b strings.Builder
	fmt.Fprintf(&b, "%s %s needs what this lab does not have yet. Add it and start the %s with:\n", n.kind, n.name, n.kind)
	fmt.Fprintf(&b, "  %s\n", n.retry)
	if len(platform) > 0 {
		fmt.Fprintf(&b, "Platform prerequisite(s) not installed: %s. One at a time:\n", strings.Join(platform, ", "))
		for _, pre := range platform {
			fmt.Fprintf(&b, "  labctl platform up %s\n", pre)
		}
	}
	if len(apps) > 0 {
		fmt.Fprintf(&b, "Required app(s) not deployed: %s. One at a time:\n", strings.Join(apps, ", "))
		for _, app := range apps {
			fmt.Fprintf(&b, "  labctl app build %s && labctl app deploy %s\n", app, app)
		}
	}
	return errors.New(strings.TrimRight(b.String(), "\n"))
}
