// SPDX-License-Identifier: Apache-2.0

package catalog

import (
	"path/filepath"
	"runtime"
	"testing"
)

// repoRoot returns the repository root by walking up from this test file.
func repoRoot(t *testing.T) string {
	t.Helper()
	_, thisFile, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot determine test file path")
	}
	// This file is in src/internal/catalog; the repo root is three levels up.
	return filepath.Clean(filepath.Join(filepath.Dir(thisFile), "..", "..", ".."))
}

// TestRepoContentValidates checks that all content under scenarios/,
// incidents/, learn/ and challenges/ passes validation, reporting failures as
// `labctl validate` does.
func TestRepoContentValidates(t *testing.T) {
	c, err := Load(repoRoot(t))
	if err != nil {
		t.Fatal(err)
	}
	if !c.IsValid() {
		for _, p := range c.Problems() {
			t.Errorf("content problem: %s", p)
		}
		t.Fatalf("%d content problem(s); all in-repo content must validate", len(c.Problems()))
	}
	// Sanity: the repo actually has content, so a silently-empty load can't pass.
	counts := c.Counts()
	if counts[KindScenario] == 0 || counts[KindIncident] == 0 {
		t.Fatalf("expected in-repo scenarios and incidents, got %+v", counts)
	}
}

// TestShippedContentStatesTrackLevelAndMinutes checks that every shipped item
// says its track, level and minutes itself rather than leaning on the
// defaults, so the catalog filters are honest about what each item is.
func TestShippedContentStatesTrackLevelAndMinutes(t *testing.T) {
	c, err := Load(repoRoot(t))
	if err != nil {
		t.Fatal(err)
	}
	for key, doc := range c.nodes {
		if doc == nil || len(doc.Content) == 0 {
			continue
		}
		stated := map[string]bool{}
		top := doc.Content[0].Content
		for i := 0; i+1 < len(top); i += 2 {
			stated[top[i].Value] = true
		}
		for _, field := range []string{"track", "level", "minutes"} {
			if !stated[field] {
				t.Errorf("%s does not set %s", c.sources[key], field)
			}
		}
		if stated["estimatedMinutes"] {
			t.Errorf("%s uses estimatedMinutes; shipped content uses minutes", c.sources[key])
		}
	}
}

// TestVerifiedContentSet pins which scenarios and incidents are marked
// verified, so changing a verified flag requires updating this test too.
func TestVerifiedContentSet(t *testing.T) {
	c, err := Load(repoRoot(t))
	if err != nil {
		t.Fatal(err)
	}

	// Every scenario has been reviewed on a live cluster. A new scenario is
	// listed here until its review passes.
	unverifiedScenarios := map[string]bool{
		"gateway-api-migration":     true,
		"supply-chain-security":     true,
		"llm-inference-serving":     true,
		"cilium-network-policy":     true,
		"cni-from-scratch":          true,
		"pod-traffic-encryption":    true,
		"cluster-edge-routing":      true,
		"cluster-dns-routing":       true,
		"service-across-clusters":   true,
		"trace-dropped-packets":     true,
		"llm-inference-routing":     true,
		"second-pod-network":        true,
		"mesh-service-identity":     true,
		"service-types":             true,
		"egress-by-domain-name":     true,
		"pod-ip-exhaustion":         true,
		"network-latency-metrics":   true,
		"mesh-access-logs":          true,
		"kubernetes-network-policy": true,
		"trace-slow-hop":            true,
		"disaster-recovery":         true,
	}
	verifiedScenarios := 0
	for _, s := range c.Scenarios() {
		if s.Verified {
			verifiedScenarios++
			if unverifiedScenarios[s.Name] {
				t.Errorf("scenario %q is marked verified but is in the unverified set", s.Name)
			}
		} else if !unverifiedScenarios[s.Name] {
			t.Errorf("scenario %q is unverified but not in the known unverified set - verify it or add it", s.Name)
		}
	}
	if verifiedScenarios != 13 {
		t.Errorf("verified scenarios = %d, want 13 (the confirmed set)", verifiedScenarios)
	}

	// Every fault has been reviewed on a live cluster. A new fault is listed
	// here until its review passes.
	unverifiedIncidents := map[string]bool{
		"config-change-not-live":      true,
		"hpa-not-scaling":             true,
		"namespace-stuck-terminating": true,
		"node-taint-not-tolerated":    true,
		"pvc-pending":                 true,
		"stray-pod-behind-service":    true,
		"volume-permission-denied":    true,
		"webhook-cert-expired":        true,
	}
	verifiedIncidents := 0
	for _, f := range c.Incidents() {
		if f.Verified {
			verifiedIncidents++
			if unverifiedIncidents[f.Name] {
				t.Errorf("incident %q is marked verified but is in the unverified set", f.Name)
			}
		} else if !unverifiedIncidents[f.Name] {
			t.Errorf("incident %q is unverified but not in the known unverified set", f.Name)
		}
	}
	if verifiedIncidents != 22 {
		t.Errorf("verified incidents = %d, want 22 (every shipped fault, all review-confirmed)", verifiedIncidents)
	}
}
