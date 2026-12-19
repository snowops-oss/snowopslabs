// SPDX-License-Identifier: Apache-2.0

package incident

import (
	"os"
	"path/filepath"
	"testing"
)

// The UI shows a fault's snippet file by its full path, so the learner can open
// it from any directory.
func TestResolved_SnippetNamesItsFullPath(t *testing.T) {
	_, root := testEngine(t)
	writeFault(t, root, "fault-a")
	dir := filepath.Join(root, "incidents", "fault-a")
	yaml, err := os.ReadFile(filepath.Join(dir, "fault.yaml"))
	if err != nil {
		t.Fatal(err)
	}
	yaml = append(yaml, []byte("snippets:\n  - label: \"The fix\"\n    path: fix.yaml\n")...)
	if err := os.WriteFile(filepath.Join(dir, "fault.yaml"), yaml, 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "fix.yaml"), []byte("kind: ConfigMap\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	e := NewEngine(root, "k3d.local")
	f, err := e.Get("fault-a")
	if err != nil {
		t.Fatal(err)
	}
	if want := filepath.Join(dir, "fix.yaml"); f.Snippets[0].FullPath != want {
		t.Errorf("FullPath = %q, want %q", f.Snippets[0].FullPath, want)
	}
}
