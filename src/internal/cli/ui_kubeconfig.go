// SPDX-License-Identifier: Apache-2.0

package cli

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/base64"
	"errors"
	"fmt"
	"net"
	"net/url"
	"os"
	"strings"
	"time"

	"github.com/spf13/cobra"
	"gopkg.in/yaml.v3"

	"github.com/snowops-oss/snowopslabs/internal/config"
	"github.com/snowops-oss/snowopslabs/internal/target"
)

// teamTLSServerName is the name the k3d API certificate carries besides the
// cluster's own addresses, so a kubeconfig that reaches the API on the lab
// machine's LAN address checks the certificate against it.
const teamTLSServerName = "kubernetes"

// apiCheckTimeout bounds each connection the kubeconfig check makes.
const apiCheckTimeout = 5 * time.Second

func uiKubeconfigCmd() *cobra.Command {
	var address string
	cmd := &cobra.Command{
		Use:   "kubeconfig",
		Short: "Write a kubeconfig that reaches the lab's cluster from another machine",
		Long: `Write the lab's kubeconfig with its API server set to this machine's address,
for the participants of a team server. The k3d API certificate does not name a
LAN address, so the file also sets tls-server-name to "kubernetes", a name the
certificate does carry. The command checks that the API answers at that address
before it prints anything.

  labctl ui kubeconfig --address 192.168.1.20 > team.kubeconfig

Without --address it uses the address "labctl ui --bind 0.0.0.0" prints first.
The file holds the cluster's admin credentials: treat it like a password.`,
		Args: cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			addrs, _ := net.InterfaceAddrs()
			out, err := teamKubeconfigFor(cmd.Context(), cfg, address, addrs)
			if err != nil {
				return err
			}
			_, err = cmd.OutOrStdout().Write(out)
			return err
		},
	}
	cmd.Flags().StringVar(&address, "address", "", "this machine's address that participants reach the cluster on (default: the first address labctl ui prints on a network bind)")
	return cmd
}

// teamKubeconfigFor reads the lab's kubeconfig, points it at address and checks
// that the API answers there. addrs are the machine's interface addresses.
func teamKubeconfigFor(ctx context.Context, lab *config.Config, address string, addrs []net.Addr) ([]byte, error) {
	if lab.Profile != target.ProviderK3d {
		return nil, fmt.Errorf("labctl ui kubeconfig is for a k3d lab, and this lab runs on %q: use its own kubeconfig", lab.Profile)
	}
	if lab.Kubeconfig == "" {
		return nil, errors.New("this lab has no kubeconfig of its own")
	}
	src, err := os.ReadFile(lab.Kubeconfig)
	if err != nil {
		return nil, fmt.Errorf("reading the lab's kubeconfig: %w\nThe cluster has not been created yet: start it with `labctl lab up`", err)
	}
	address, err = chooseTeamAddress(address, addrs)
	if err != nil {
		return nil, err
	}
	out, server, ca, err := teamKubeconfig(src, address)
	if err != nil {
		return nil, err
	}
	if err := checkTeamAPI(ctx, server, teamTLSServerName, ca); err != nil {
		return nil, err
	}
	return out, nil
}

// chooseTeamAddress returns address when it is one of the machine's, and
// otherwise the address `labctl ui --bind 0.0.0.0` prints first. An address
// that is not one of the machine's is an error, as is a machine with none.
func chooseTeamAddress(address string, addrs []net.Addr) (string, error) {
	lan := lanAddresses(addrs)
	if address == "" {
		if len(lan) == 0 {
			return "", errors.New("this machine has no network address to give out: pass one with --address")
		}
		return lan[0], nil
	}
	ip := net.ParseIP(address)
	if ip == nil {
		return "", fmt.Errorf("--address %q is not an IP address", address)
	}
	for _, a := range addrs {
		if ipn, ok := a.(*net.IPNet); ok && ipn.IP.Equal(ip) {
			return ip.String(), nil
		}
	}
	return "", fmt.Errorf("--address %s is not one of this machine's addresses (%s)", address, strings.Join(lan, ", "))
}

// teamKubeconfig rewrites a kubeconfig that holds the lab's one cluster: the
// server keeps its port and takes address as its host, and tls-server-name is
// set to "kubernetes". It returns the file, the new server URL and the
// cluster's CA certificate (PEM, nil when the file has none inline).
func teamKubeconfig(src []byte, address string) (out []byte, server string, ca []byte, err error) {
	var doc map[string]any
	if err := yaml.Unmarshal(src, &doc); err != nil {
		return nil, "", nil, fmt.Errorf("reading the lab's kubeconfig: %w", err)
	}
	clusters, _ := doc["clusters"].([]any)
	if len(clusters) != 1 {
		return nil, "", nil, fmt.Errorf("the lab's kubeconfig holds %d clusters, want exactly 1", len(clusters))
	}
	entry, _ := clusters[0].(map[string]any)
	cluster, _ := entry["cluster"].(map[string]any)
	old, _ := cluster["server"].(string)
	u, perr := url.Parse(old)
	if perr != nil || u.Port() == "" {
		return nil, "", nil, fmt.Errorf("the lab's kubeconfig has no usable API server address (%q)", old)
	}
	server = "https://" + net.JoinHostPort(address, u.Port())
	cluster["server"] = server
	cluster["tls-server-name"] = teamTLSServerName
	if data, ok := cluster["certificate-authority-data"].(string); ok {
		ca, _ = base64.StdEncoding.DecodeString(data)
	}
	out, err = yaml.Marshal(doc)
	if err != nil {
		return nil, "", nil, err
	}
	return out, server, ca, nil
}

// checkTeamAPI completes a TLS handshake with the API at server, checking its
// certificate against tlsServerName and, when given, the cluster's CA. A
// cluster that is down is told apart from an address that cannot be reached.
func checkTeamAPI(ctx context.Context, server, tlsServerName string, ca []byte) error {
	u, err := url.Parse(server)
	if err != nil {
		return err
	}
	conf := &tls.Config{ServerName: tlsServerName, MinVersion: tls.VersionTLS12}
	if len(ca) > 0 {
		pool := x509.NewCertPool()
		if !pool.AppendCertsFromPEM(ca) {
			return errors.New("the lab's kubeconfig has a CA certificate that cannot be read")
		}
		conf.RootCAs = pool
	}
	err = handshake(ctx, u.Host, conf)
	if err == nil {
		return nil
	}
	var bad *tls.CertificateVerificationError
	if errors.As(err, &bad) {
		return fmt.Errorf("the cluster's API at %s answered with a certificate that does not match %q: %w", u.Host, tlsServerName, err)
	}
	// Without the API on this machine's own loopback, the cluster is down.
	local, derr := (&net.Dialer{Timeout: apiCheckTimeout}).DialContext(ctx, "tcp", net.JoinHostPort("127.0.0.1", u.Port()))
	if derr != nil {
		return fmt.Errorf("the cluster's API does not answer on this machine (port %s): is the lab running? Start it with `labctl lab up`", u.Port())
	}
	_ = local.Close()
	return fmt.Errorf("the cluster's API answers on this machine but not at %s: %w\nCheck that the firewall lets the port through", u.Host, err)
}

// handshake dials addr and completes a TLS handshake with conf.
func handshake(ctx context.Context, addr string, conf *tls.Config) error {
	d := &tls.Dialer{NetDialer: &net.Dialer{Timeout: apiCheckTimeout}, Config: conf}
	ctx, cancel := context.WithTimeout(ctx, apiCheckTimeout)
	defer cancel()
	c, err := d.DialContext(ctx, "tcp", addr)
	if err != nil {
		return err
	}
	return c.Close()
}
