// SPDX-License-Identifier: Apache-2.0

package catalog

import (
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"testing"

	"github.com/snowops-oss/snowopslabs/pkg/scenario"
)

// clonePath matches a path that only resolves from the root of a clone, such
// as scenarios/<name>/manifests/x.yaml or bin/labctl. A path after
// {{.ProjectRoot}}/ is a full path once rendered, so the "/" before it keeps it
// from matching.
var clonePath = regexp.MustCompile("(?:^|[\\s'\"`(=])((?:scenarios|incidents|apps|runtimes|platform|src|docs)/[^\\s'\"`),]*|bin/labctl)")

// clonePaths returns the clone-relative paths in text. apps/v1 is a Kubernetes
// API group, not a directory.
func clonePaths(text string) []string {
	var found []string
	for _, m := range clonePath.FindAllStringSubmatch(text, -1) {
		if !strings.HasPrefix(m[1], "apps/v1") {
			found = append(found, m[1])
		}
	}
	return found
}

func TestClonePaths(t *testing.T) {
	tests := []struct {
		name string
		text string
		want []string
	}{
		{name: "kubectl on a scenario file", text: "kubectl apply -f scenarios/demo/manifests/pdb.yaml", want: []string{"scenarios/demo/manifests/pdb.yaml"}},
		{name: "quoted app source", text: "edit 'apps/go-api/main.go' first", want: []string{"apps/go-api/main.go"}},
		{name: "binary in a clone", text: "bin/labctl scenario up demo", want: []string{"bin/labctl"}},
		{name: "doc in parentheses", text: "(see docs/runbooks/R13.md)", want: []string{"docs/runbooks/R13.md"}},
		{name: "several in one line", text: "cat incidents/x/hints.md and platform/a/values.yaml", want: []string{"incidents/x/hints.md", "platform/a/values.yaml"}},
		{name: "lab script through the project root", text: "bash {{.ProjectRoot}}/scenarios/demo/scripts/run.sh"},
		{name: "rendered home path", text: "kubectl apply -f ~/snowopslabs/scenarios/demo/pdb.yaml"},
		{name: "kubernetes api group", text: "apiVersion: apps/v1"},
		{name: "url path", text: "https://keda.sh/docs/latest/scalers/"},
		{name: "system binary", text: "#!/bin/sh"},
		{name: "binary inside a container", text: "kubectl exec kafka-0 -- bin/kafka-topics.sh --list"},
		{name: "scenario-relative file for labctl", text: "labctl scenario render demo manifests/pdb.yaml | kubectl apply -f -"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := clonePaths(tt.text); !slices.Equal(got, tt.want) {
				t.Errorf("clonePaths(%q) = %q, want %q", tt.text, got, tt.want)
			}
		})
	}
}

// learnerText is one piece of shipped text a learner reads, and where it is.
type learnerText struct{ where, text string }

func snippetText(where string, snips []scenario.Snippet) []learnerText {
	var out []learnerText
	for _, sn := range snips {
		out = append(out,
			learnerText{where + " snippet label", sn.Label},
			learnerText{where + " snippet description", sn.Description},
			learnerText{where + " snippet apply", sn.Apply})
	}
	return out
}

func referenceText(where string, refs []scenario.Reference) []learnerText {
	var out []learnerText
	for _, r := range refs {
		out = append(out, learnerText{where + " reference note", r.Note})
	}
	return out
}

func readLearnerFile(t *testing.T, where, path string) learnerText {
	t.Helper()
	data, err := os.ReadFile(path) //nolint:gosec // a file inside the repository's own content
	if err != nil {
		t.Fatal(err)
	}
	return learnerText{where, string(data)}
}

// shippedLearnerText collects every field and file of the shipped content that
// a learner reads in the CLI, the UI or on the website.
func shippedLearnerText(t *testing.T, c *Catalog) []learnerText {
	t.Helper()
	var out []learnerText
	for _, s := range c.Scenarios() {
		at := "scenarios/" + s.Name + "/scenario.yaml"
		out = append(out, learnerText{at + " displayName", s.DisplayName}, learnerText{at + " description", s.Description})
		for _, o := range s.Objectives {
			out = append(out, learnerText{at + " objective", o})
		}
		for _, st := range s.Stages {
			out = append(out, learnerText{at + " stage description", st.Description})
		}
		for _, chk := range s.Checks {
			out = append(out, learnerText{at + " check " + chk.Name + " remediation", chk.Remediation})
		}
		for _, cmd := range s.Explore.Commands {
			out = append(out, learnerText{at + " explore command label", cmd.Label}, learnerText{at + " explore command", cmd.Command})
		}
		for _, tip := range s.Explore.Tips {
			out = append(out, learnerText{at + " tip", tip})
		}
		for _, p := range s.Parameters {
			out = append(out, learnerText{at + " parameter description", p.Description})
		}
		out = append(out, snippetText(at, s.Snippets)...)
		out = append(out, referenceText(at, s.References)...)
	}
	for _, f := range c.Incidents() {
		at := "incidents/" + f.Name
		out = append(out,
			learnerText{at + "/fault.yaml displayName", f.DisplayName},
			learnerText{at + "/fault.yaml description", f.Description},
			learnerText{at + "/fault.yaml detection remediation", f.Detection.Remediation},
			readLearnerFile(t, at+"/hints.md", filepath.Join(f.Dir, "hints.md")),
			readLearnerFile(t, at+"/solution.md", filepath.Join(f.Dir, "solution.md")))
		out = append(out, snippetText(at+"/fault.yaml", f.Snippets)...)
		out = append(out, referenceText(at+"/fault.yaml", f.References)...)
	}
	for _, p := range c.Paths() {
		at := "learn/" + p.Name
		out = append(out, learnerText{at + " description", p.Description})
		for _, m := range p.Modules {
			out = append(out, learnerText{at + " module " + m.Name, m.DisplayName}, learnerText{at + " module " + m.Name + " action", m.Action.Ref})
			if m.Intro != "" {
				dir := filepath.Dir(c.Source(KindPath, p.Name))
				out = append(out, readLearnerFile(t, at+"/"+m.Intro, filepath.Join(dir, m.Intro)))
			}
		}
	}
	for _, ch := range c.Challenges() {
		out = append(out, learnerText{"challenges/" + ch.Name + " description", ch.Description})
	}
	return out
}

// TestShippedLearnerTextNamesNoClonePath keeps every step working from any
// directory: lab files and scripts are named through {{.ProjectRoot}}, which
// renders as a full path, and labctl by its name on PATH.
func TestShippedLearnerTextNamesNoClonePath(t *testing.T) {
	c, err := Load(repoRoot(t))
	if err != nil {
		t.Fatal(err)
	}
	texts := shippedLearnerText(t, c)
	if len(texts) < 100 {
		t.Fatalf("collected only %d pieces of learner text; the walk is missing content", len(texts))
	}
	for _, lt := range texts {
		for _, p := range clonePaths(lt.text) {
			t.Errorf("%s names %s, which only resolves from the root of a clone: write {{.ProjectRoot}}/%s, or labctl for bin/labctl", lt.where, p, p)
		}
	}
}
