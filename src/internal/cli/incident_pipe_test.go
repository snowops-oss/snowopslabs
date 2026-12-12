// SPDX-License-Identifier: Apache-2.0

package cli

import (
	"os"
	"os/exec"
	"strings"
	"testing"

	"github.com/snowops-oss/snowopslabs/internal/labtest"
)

// A passing status removes the fault record itself, even when whatever reads
// its output has gone away. Only a real process gets SIGPIPE, so the test runs
// itself again as labctl.
func TestIncidentStatus_ClosedPipeStillTidies(t *testing.T) {
	if root := os.Getenv("LABCTL_PIPE_CHILD"); root != "" {
		rootCmd.SetArgs([]string{"--project-dir", root, "incident", "status"})
		if err := rootCmd.ExecuteContext(t.Context()); err != nil {
			os.Exit(1)
		}
		os.Exit(0)
	}

	l := newTerminal(t)
	l.mustRun("incident", "inject", labtest.Fault)
	l.remove(faultMarker) // the learner's own fix

	r, w, err := os.Pipe()
	if err != nil {
		t.Fatal(err)
	}
	if err := r.Close(); err != nil {
		t.Fatal(err)
	}
	var stderr strings.Builder
	child := exec.CommandContext(t.Context(), os.Args[0], "-test.run=^TestIncidentStatus_ClosedPipeStillTidies$")
	child.Env = append(os.Environ(), "LABCTL_PIPE_CHILD="+l.Root)
	child.Stdout, child.Stderr = w, &stderr
	if err := child.Run(); err != nil {
		t.Errorf("status with a closed stdout: %v\n%s", err, stderr.String())
	}
	_ = w.Close()

	if got := l.mustRun("incident", "status"); !strings.Contains(got.stdout, "No incident is active") {
		t.Errorf("the hand-fixed incident was not tidied up:\n%s", got.stdout)
	}
}
