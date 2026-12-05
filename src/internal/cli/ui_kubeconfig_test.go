// SPDX-License-Identifier: Apache-2.0

package cli

import (
	"context"
	"encoding/pem"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"

	"gopkg.in/yaml.v3"

	"github.com/snowops-oss/snowopslabs/internal/config"
)

// labKubeconfig is the shape of the file k3d writes for the lab's one cluster.
func labKubeconfig(server, caData string) string {
	return `apiVersion: v1
kind: Config
current-context: k3d-snowops
clusters:
- name: k3d-snowops
  cluster:
    certificate-authority-data: ` + caData + `
    server: ` + server + `
contexts:
- name: k3d-snowops
  context:
    cluster: k3d-snowops
    user: admin@k3d-snowops
users:
- name: admin@k3d-snowops
  user:
    client-certificate-data: Y2VydA==
    client-key-data: a2V5
`
}

func ipAddrs(t *testing.T, ips ...string) []net.Addr {
	t.Helper()
	var out []net.Addr
	for _, s := range ips {
		ip := net.ParseIP(s)
		if ip == nil {
			t.Fatalf("bad test address %q", s)
		}
		out = append(out, &net.IPNet{IP: ip, Mask: net.CIDRMask(24, 32)})
	}
	return out
}

func TestTeamKubeconfig_RewritesServerAndTLSName(t *testing.T) {
	src := labKubeconfig("https://0.0.0.0:6443", "Y2E=")
	out, server, ca, err := teamKubeconfig([]byte(src), "192.168.1.20")
	if err != nil {
		t.Fatal(err)
	}
	if server != "https://192.168.1.20:6443" {
		t.Errorf("server %q, want https://192.168.1.20:6443", server)
	}
	if string(ca) != "ca" {
		t.Errorf("CA %q, want the decoded certificate-authority-data", ca)
	}
	var doc struct {
		Clusters []struct {
			Name    string `yaml:"name"`
			Cluster struct {
				Server        string `yaml:"server"`
				TLSServerName string `yaml:"tls-server-name"`
				CAData        string `yaml:"certificate-authority-data"`
			} `yaml:"cluster"`
		} `yaml:"clusters"`
		CurrentContext string `yaml:"current-context"`
		Users          []struct {
			Name string `yaml:"name"`
		} `yaml:"users"`
	}
	if err := yaml.Unmarshal(out, &doc); err != nil {
		t.Fatalf("output is not YAML: %v\n%s", err, out)
	}
	c := doc.Clusters[0]
	if c.Name != "k3d-snowops" || c.Cluster.Server != server || c.Cluster.TLSServerName != "kubernetes" || c.Cluster.CAData != "Y2E=" {
		t.Errorf("cluster %+v, want the same cluster at %s with tls-server-name kubernetes and its CA kept", c, server)
	}
	if doc.CurrentContext != "k3d-snowops" || len(doc.Users) != 1 || doc.Users[0].Name != "admin@k3d-snowops" {
		t.Errorf("context and users were not kept: %+v", doc)
	}
}

func TestTeamKubeconfig_IPv6AddressIsBracketed(t *testing.T) {
	_, server, _, err := teamKubeconfig([]byte(labKubeconfig("https://127.0.0.1:6550", "Y2E=")), "fd00::5")
	if err != nil {
		t.Fatal(err)
	}
	if server != "https://[fd00::5]:6550" {
		t.Errorf("server %q, want https://[fd00::5]:6550", server)
	}
}

func TestTeamKubeconfig_Failures(t *testing.T) {
	tests := []struct {
		name, src, wantErr string
	}{
		{"not YAML", "clusters: [", "reading the lab's kubeconfig"},
		{"no cluster", "apiVersion: v1\nclusters: []\n", "holds 0 clusters"},
		{"two clusters", "clusters:\n- name: a\n  cluster: {server: 'https://0.0.0.0:1'}\n- name: b\n  cluster: {server: 'https://0.0.0.0:2'}\n", "holds 2 clusters"},
		{"server without a port", labKubeconfig("https://0.0.0.0", "Y2E="), "no usable API server address"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			_, _, _, err := teamKubeconfig([]byte(tt.src), "192.168.1.20")
			if err == nil || !strings.Contains(err.Error(), tt.wantErr) {
				t.Errorf("error %v, want one containing %q", err, tt.wantErr)
			}
		})
	}
}

func TestChooseTeamAddress(t *testing.T) {
	addrs := ipAddrs(t, "127.0.0.1", "10.0.0.7", "192.168.1.20")
	tests := []struct {
		name, flag, want, wantErr string
		addrs                     []net.Addr
	}{
		{"default is the first LAN address", "", "10.0.0.7", "", addrs},
		{"one of the machine's addresses", "192.168.1.20", "192.168.1.20", "", addrs},
		{"not one of the machine's addresses", "192.168.1.99", "", "not one of this machine's addresses (10.0.0.7, 192.168.1.20)", addrs},
		{"not an IP address", "lab.local", "", "not an IP address", addrs},
		{"no address to default to", "", "", "no network address", ipAddrs(t, "127.0.0.1")},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := chooseTeamAddress(tt.flag, tt.addrs)
			if tt.wantErr != "" {
				if err == nil || !strings.Contains(err.Error(), tt.wantErr) {
					t.Fatalf("error %v, want one containing %q", err, tt.wantErr)
				}
				return
			}
			if err != nil || got != tt.want {
				t.Errorf("got %q, %v; want %q", got, err, tt.want)
			}
		})
	}
}

func TestTeamKubeconfigFor_Failures(t *testing.T) {
	dir := t.TempDir()
	missing := filepath.Join(dir, "missing")
	tests := []struct {
		name    string
		lab     config.Config
		wantErr string
	}{
		{"not a k3d lab", config.Config{Profile: "kind", Kubeconfig: missing}, `runs on "kind"`},
		{"no kubeconfig of its own", config.Config{Profile: "k3d"}, "no kubeconfig of its own"},
		{"the cluster was never created", config.Config{Profile: "k3d", Kubeconfig: missing}, "labctl lab up"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			_, err := teamKubeconfigFor(context.Background(), &tt.lab, "", ipAddrs(t, "10.0.0.7"))
			if err == nil || !strings.Contains(err.Error(), tt.wantErr) {
				t.Errorf("error %v, want one containing %q", err, tt.wantErr)
			}
		})
	}
}

// A lab whose API does not answer is reported as not running, and nothing is
// written for the participants.
func TestTeamKubeconfigFor_ClusterNotRunning(t *testing.T) {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	port := ln.Addr().(*net.TCPAddr).Port
	_ = ln.Close() // nothing listens on the port any more
	path := filepath.Join(t.TempDir(), "kubeconfig")
	src := labKubeconfig("https://0.0.0.0:"+strconv.Itoa(port), "")
	if err := os.WriteFile(path, []byte(src), 0o600); err != nil {
		t.Fatal(err)
	}
	lab := &config.Config{Profile: "k3d", Kubeconfig: path}
	out, err := teamKubeconfigFor(context.Background(), lab, "127.0.0.1", ipAddrs(t, "127.0.0.1"))
	if err == nil || !strings.Contains(err.Error(), "is the lab running?") || len(out) != 0 {
		t.Errorf("got %q, %v; want no file and an error that asks whether the lab is running", out, err)
	}
}

func TestCheckTeamAPI(t *testing.T) {
	srv := httptest.NewTLSServer(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {}))
	defer srv.Close()
	ca := pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: srv.Certificate().Raw})
	// The httptest certificate names example.com and 127.0.0.1, not "kubernetes".
	if err := checkTeamAPI(context.Background(), srv.URL, "example.com", ca); err != nil {
		t.Errorf("API with a certificate for the name: %v", err)
	}
	err := checkTeamAPI(context.Background(), srv.URL, "kubernetes", ca)
	if err == nil || !strings.Contains(err.Error(), `does not match "kubernetes"`) {
		t.Errorf("certificate for another name: %v, want a mismatch error", err)
	}
	if err := checkTeamAPI(context.Background(), srv.URL, "example.com", []byte("not pem")); err == nil || !strings.Contains(err.Error(), "CA certificate that cannot be read") {
		t.Errorf("unreadable CA: %v", err)
	}
}
