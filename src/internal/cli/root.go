// SPDX-License-Identifier: Apache-2.0

// Package cli implements the labctl command tree with cobra. Commands parse
// their input and call the services, engines and registries built in the root
// command's PersistentPreRunE.
package cli

import (
	"context"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"os"
	"os/signal"
	"path/filepath"
	"regexp"
	"runtime/debug"
	"slices"
	"strconv"
	"strings"
	"syscall"

	"github.com/spf13/cobra"

	"github.com/snowops-oss/snowopslabs/internal/config"
	"github.com/snowops-oss/snowopslabs/internal/display"
	"github.com/snowops-oss/snowopslabs/internal/executor"
	"github.com/snowops-oss/snowopslabs/internal/incident"
	"github.com/snowops-oss/snowopslabs/internal/labcheck"
	"github.com/snowops-oss/snowopslabs/internal/platform"
	"github.com/snowops-oss/snowopslabs/internal/runtime"
	"github.com/snowops-oss/snowopslabs/internal/scenario"
	"github.com/snowops-oss/snowopslabs/internal/services"
	"github.com/snowops-oss/snowopslabs/internal/toolchain"
	"github.com/snowops-oss/snowopslabs/internal/workload"
)

var (
	projectDir string
	verbose    bool
	// appOverride binds scenarios and faults to a different application for one
	// command, without editing .env. Empty means "use APP_NAME".
	appOverride string

	cfg        *config.Config
	scriptExec *executor.Executor
	reg        *platform.Registry
	scenes     *scenario.Engine
	incEng     *incident.Engine
	svcReg     *services.Registry
	rtm        *runtime.Manager
)

var rootCmd = &cobra.Command{
	Use:   "labctl",
	Short: "SnowOps Labs - the platform engineering simulator",
	Long: `labctl runs SnowOps Labs, the platform engineering simulator: a local lab you
break and fix, starting with Kubernetes. New here? Run: labctl start

An incident breaks the lab and you fix it. A scenario is a setup you build and
get graded on. A challenge is a timed incident, scored.`,
	// With no command, labctl prints a short screen with the first command
	// to run instead of the full help.
	Args: cobra.NoArgs,
	RunE: func(cmd *cobra.Command, _ []string) error {
		printWelcome(cmd.OutOrStdout())
		return nil
	},
	PersistentPreRunE: func(cmd *cobra.Command, args []string) error {
		// Arguments and flags are valid by the time this runs, so an error
		// from here on is a runtime failure (a helm error, a failing check)
		// and is printed without the command's usage text.
		cmd.SilenceUsage = true

		// Some commands, such as doctor, must work even when this setup
		// would fail.
		if skipSharedInit(cmd) {
			return nil
		}

		// Set the log level first, so the debug output below is shown.
		logLevel := slog.LevelWarn
		if verbose {
			logLevel = slog.LevelDebug
		}
		slog.SetDefault(slog.New(slog.NewTextHandler(os.Stderr, &slog.HandlerOptions{Level: logLevel})))

		slog.Debug("loading config", "projectDir", projectDir)
		var err error
		cfg, err = config.Load(projectDir)
		if errors.Is(err, config.ErrNoLab) && cmd == startCmd {
			// start is the first command a newcomer runs, so it offers to
			// download the lab instead of failing.
			if err = offerLab(cmd); err == nil {
				cfg, err = config.Load(projectDir)
			}
		}
		if err != nil {
			return fmt.Errorf("loading config: %w", err)
		}
		slog.Debug("config loaded", "root", cfg.ProjectRoot, "profile", cfg.Profile, "cluster", cfg.ClusterName)
		binary := cmd.Root().Version
		if msg := versionSkew(binary, buildCommit(binary), config.LabVersion(cfg.ProjectRoot),
			config.LabCommit(cfg.ProjectRoot), cfg.ProjectRoot, labctlUpgrade(executable(), cfg.ProjectRoot)); msg != "" {
			fmt.Fprintln(cmd.ErrOrStderr(), msg)
		}
		legacyState := filepath.Join(cfg.ProjectRoot, ".labctl")
		switch moved, err := config.MigrateState(legacyState, cfg.StateDir); {
		case err != nil:
			fmt.Fprintf(cmd.ErrOrStderr(), "Warning: %v\n", err)
		case moved:
			fmt.Fprintf(cmd.ErrOrStderr(), "Moved the lab state from %s to %s.\n",
				display.Text(legacyState, cfg.ProjectRoot, cfg.StateDir, cliCurrentDir()),
				display.Text(cfg.StateDir, cfg.ProjectRoot, cfg.StateDir, cliCurrentDir()))
		}

		ctx := cmd.Context()
		if ctx == nil {
			ctx = context.Background()
		}
		if err := useLabCluster(ctx, cmd, toolchain.NewExec(), cfg); err != nil {
			return err
		}

		scriptExec = executor.New(cfg.ProjectRoot)
		for k, v := range labEnv() {
			scriptExec.SetEnv(k, v)
		}
		reg = platform.NewRegistryWithNamespace(cfg.ProjectRoot, cfg.MonitoringNamespace)
		reg.StateRoot = cfg.StateDir
		// The workload binding both engines resolve {{.Workload*}} against.
		// APP_NAME selects it (ADR-0014); --app overrides it for one command,
		// and bindWorkload treats that deliberate choice more strictly.
		appName := cfg.AppName
		if pinsWorkload(cmd) {
			// Challenges and learning paths always use the default app; see
			// pinsWorkload.
			if appOverride != "" {
				return fmt.Errorf(
					"--app does not apply to %s: challenges and learning paths are graded against the default workload (%s) so par times and scores stay comparable.\n"+
						"To try your own application against the same fault, run the underlying scenario or incident directly:\n"+
						"  labctl incident inject <name> --app %s",
					cmd.CommandPath(), workload.DefaultApp, appOverride)
			}
			appName = workload.DefaultApp
		} else if appOverride != "" {
			appName = appOverride
		}
		if err := bindWorkload(appName, appOverride != ""); err != nil {
			return err
		}
		svcReg = services.NewRegistry(cfg.ProjectRoot)
		rtm = runtime.NewManager(cfg.ProjectRoot, cfg.ClusterName)
		slog.Debug("registries initialised", "runtimes", rtm.Names())
		return nil
	},
}

// bindWorkload binds the lab to the named app: it sets WORKLOAD_* on
// scriptExec and rebuilds the scenario and incident engines (ADR-0014).
// `labctl compare` calls it again for each app it measures.
//
// explicit is true when the user named the app (--app, or --apps in compare)
// rather than it coming from APP_NAME. For an explicit name, a missing or
// malformed app.env is an error. Otherwise the defaults are used, so other
// commands still work; `labctl app verify` reports the problem.
func bindWorkload(appName string, explicit bool) error {
	bound := workload.Default(appName)
	var boundContract workload.Contract
	appCfg, appErr := config.LoadAppConfig(cfg.ProjectRoot, appName)
	switch {
	case appErr != nil && explicit:
		return fmt.Errorf("app %s: %w", appName, appErr)
	case appErr != nil:
		slog.Debug("workload binding fell back to defaults", "app", appName, "err", appErr)
	default:
		bound = appCfg.Workload()
		boundContract = appCfg.Contract
	}
	slog.Debug("workload bound", "app", bound.Name, "namespace", bound.Namespace,
		"port", bound.Port, "capabilities", boundContract.Capabilities)

	// Component and fault scripts read the bound app from these.
	scriptExec.SetEnv("WORKLOAD_NAME", bound.Name)
	scriptExec.SetEnv("WORKLOAD_NAMESPACE", bound.Namespace)
	scriptExec.SetEnv("WORKLOAD_PORT", bound.Port)
	scriptExec.SetEnv("WORKLOAD_METRIC", bound.Metric)

	extraRoots := contentRoots()[1:]
	scenes = scenario.NewEngine(cfg.ProjectRoot, cfg.DomainSuffix, cfg.Profile, extraRoots...)
	scenes.StateRoot = cfg.StateDir
	scenes.MonitoringNamespace = cfg.MonitoringNamespace
	scenes.IngressClass = cfg.IngressClass
	scenes.IngressURLSuffix = cfg.IngressURLSuffix()
	scenes.Workload = bound
	scenes.Contract = boundContract

	incEng = incident.NewEngine(cfg.ProjectRoot, cfg.DomainSuffix, extraRoots...)
	incEng.ScenarioActive = scenes.IsActive
	incEng.StateRoot = cfg.StateDir
	incEng.IngressURLSuffix = cfg.IngressURLSuffix()
	incEng.MonitoringNamespace = cfg.MonitoringNamespace
	incEng.Workload = bound
	incEng.AlertmanagerURL = labcheck.AlertmanagerURL(cfg)
	attachAdmissionGate()
	preflight.Lock()
	clear(preflight.ready)
	preflight.Unlock()
	scenes.RequireTargets = requireTargets
	incEng.RequireTargets = requireTargets
	return nil
}

// rebindTo binds the lab to an app recorded in state: the app a scenario was
// activated against, or a fault injected into. It uses bindWorkload so the
// scripts' WORKLOAD_* change too. It does nothing when app is empty or already
// bound.
func rebindTo(app string) error {
	if app == "" || app == scenes.Workload.Name {
		return nil
	}
	return bindWorkload(app, true)
}

// pinsWorkload reports whether a command must run against the default workload
// regardless of --app or APP_NAME.
//
// Challenges and learning paths are scored and timed against the default app,
// so results stay comparable. To try another app, run the underlying scenario
// or incident with --app.
func pinsWorkload(cmd *cobra.Command) bool {
	for c := cmd; c != nil; c = c.Parent() {
		switch c.Name() {
		case "challenge", "path":
			return true
		}
	}
	return false
}

// skipSharedInit reports whether a command runs without the setup in
// PersistentPreRunE (config, scriptExec and the engines). These commands
// diagnose a broken environment (doctor), need no config (help, completion,
// validate, labctl on its own), load it themselves (shell completion requests),
// download the lab (get), run labctl again for each request (mcp), or operate
// directly on the run store.
//
// Run-store commands are skipped only under `runs`: other commands
// with those names, such as `scenario list`, need the engines.
func skipSharedInit(cmd *cobra.Command) bool {
	if cmd.Use == "labctl" {
		return true // the no-argument screen
	}
	switch cmd.Name() {
	case "completion", cobra.ShellCompRequestCmd, "help", "doctor", "runs", "validate", "get", "mcp":
		return true
	case "list", "logs", "cancel", "recover":
		p := cmd.Parent()
		return p != nil && p.Name() == "runs"
	case "usage":
		return true
	case "on", "off", "status", "show":
		// The usage counts need only the home directory, so they work
		// before there is a lab.
		p := cmd.Parent()
		return p != nil && p.Name() == "usage"
	}
	return false
}

// helpGroup is one heading of `labctl --help` and the commands under it, in
// the order they are listed.
type helpGroup struct {
	id       string
	title    string
	commands []string
}

// Command group IDs, in the order `labctl --help` lists them. cobra prints
// help, completion and the version flag outside every group.
const (
	groupStart    = "start"
	groupLab      = "lab"
	groupGameDay  = "gameday"
	groupAdvanced = "advanced"
	groupAuthor   = "author"
)

// helpGroups is the first screen of `labctl --help`: what a newcomer needs
// first, then the lab's day-to-day commands, then the rest.
var helpGroups = []helpGroup{
	{groupStart, "Start here:", []string{"start", "incident", "scenario", "path", "ui", "doctor", "status"}},
	{groupLab, "Your lab:", []string{"reset", "teardown", "results", "app", "traffic", "get", "mcp", "usage"}},
	{groupGameDay, "Game days:", []string{"challenge", "users"}},
	{groupAdvanced, "Advanced:", []string{"lab", "runtime", "platform", "service", "hosts", "setup-tools", "compare", "runs"}},
	{groupAuthor, "Author:", []string{"validate"}},
}

// commandGroups assigns every top-level command to its help group.
var commandGroups = func() map[string]string {
	m := map[string]string{}
	for _, g := range helpGroups {
		for _, name := range g.commands {
			m[name] = g.id
		}
	}
	return m
}()

// hiddenCommands work as usual but are left out of the help: they are run
// for the user (open-link, by the snowops:// link handler) or have been
// replaced and print the command to use instead (init, check).
var hiddenCommands = map[string]bool{"open-link": true, "init": true, "check": true}

// groupCommands adds the help groups to root, puts each top-level command in
// its group and lists the commands in the order of helpGroups. A command
// missing from commandGroups stays under "Additional Commands", which
// TestCommandGroups rejects.
func groupCommands(root *cobra.Command) {
	if !root.ContainsGroup(groupStart) {
		for _, g := range helpGroups {
			root.AddGroup(&cobra.Group{ID: g.id, Title: g.title})
		}
	}
	useHelpFlags(root)
	// Keep the order the groups are written in, not alphabetical.
	cobra.EnableCommandSorting = false
	existing := root.Commands()
	root.ResetCommands()
	rank := map[string]int{}
	for _, g := range helpGroups {
		for _, name := range g.commands {
			rank[name] = len(rank) + 1
		}
	}
	slices.SortStableFunc(existing, func(a, b *cobra.Command) int { return rank[a.Name()] - rank[b.Name()] })
	root.AddCommand(existing...)
	for _, c := range existing {
		if id, ok := commandGroups[c.Name()]; ok {
			c.GroupID = id
		}
		c.Hidden = c.Hidden || hiddenCommands[c.Name()]
	}
}

// welcomeCommands are the commands the no-argument screen lists.
var welcomeCommands = []nextStep{
	{"labctl start", "build a lab and get your first incident"},
	{"labctl incident status", "check whether your fix worked"},
	{"labctl incident hint", "a hint when you are stuck"},
	{"labctl scenario list", "scenarios to build and get graded on"},
	{"labctl ui", "the lab in your browser"},
	{"labctl status", "what the lab has and whether it is healthy"},
}

// printWelcome is what `labctl` with no command prints: what it is, the one
// command to start with, the most used ones and where the rest are.
func printWelcome(out io.Writer) {
	fmt.Fprintln(out, "labctl runs SnowOps Labs, the platform engineering simulator: break a lab, then fix it.")
	fmt.Fprintln(out, "\nNew here? Run: labctl start")
	fmt.Fprintln(out, "\nMost used:")
	width := 0
	for _, c := range welcomeCommands {
		width = max(width, len(c.command))
	}
	for _, c := range welcomeCommands {
		fmt.Fprintf(out, "  %-*s   %s\n", width, c.command, c.why)
	}
	fmt.Fprintln(out, "\nRun labctl help for everything.")
}

// SetVersion sets the version `labctl --version` prints. An empty v becomes
// "dev".
func SetVersion(v string) {
	if v == "" {
		v = "dev"
	}
	rootCmd.Version = v
	rootCmd.SetVersionTemplate("labctl {{.Version}}\n")
}

// Execute stamps the version and runs the root command. version comes from the
// build-time -X main.version ldflag (see cmd/labctl/main.go).
func Execute(version string) {
	SetVersion(version)
	groupCommands(rootCmd)
	if err := addUserBinToPath(); err != nil {
		slog.Warn("could not add ~/.local/bin to PATH; tools installed there may not be found", "err", err)
	}
	// Ctrl-C and SIGTERM cancel the command's context instead of killing the
	// process, so the run engine stops its scripts' process groups and records
	// the runs as cancelled.
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	err := rootCmd.ExecuteContext(ctx)
	stop()
	if err != nil {
		os.Exit(1)
	}
}

// versionSkew warns when the labctl binary and the lab at root (its
// LAB_VERSION) belong to different releases, and says how to bring the older
// one forward: labctl get --upgrade for the lab, upgrade for labctl. A
// development build carries a commit instead of a release, so it is compared
// by commit: commit is the one labctl was built from and head the one the lab
// has checked out. It says nothing for a lab without LAB_VERSION.
func versionSkew(binary, commit, lab, head, root, upgrade string) string {
	binary = strings.TrimPrefix(binary, "v")
	lab = strings.TrimPrefix(lab, "v")
	if lab == "" {
		return ""
	}
	if isDevBuild(binary) {
		return devSkew(commit, head, root)
	}
	if binary == lab {
		return ""
	}
	if strings.Contains(lab, "-") {
		return fmt.Sprintf("Warning: labctl is %s but %s is development content (%s). Use a release:\n"+
			"  cd %s && git switch stable && ./install.sh\n"+
			"or build labctl from this checkout:\n"+
			"  cd %s && make cli-install", binary, root, lab, root, root)
	}
	if releaseNewer(binary, lab) {
		return fmt.Sprintf("Warning: labctl is %s but the lab in %s is %s. Bring the lab up to %s:\n"+
			"  labctl get --upgrade", binary, root, lab, binary)
	}
	return fmt.Sprintf("Warning: labctl is %s but the lab in %s is %s. Upgrade labctl to match it:\n"+
		"  %s", binary, root, lab, upgrade)
}

// releaseNewer reports whether release a (X.Y.Z) is newer than release b.
// A version that does not parse is never newer.
func releaseNewer(a, b string) bool {
	pa, okA := releaseParts(a)
	pb, okB := releaseParts(b)
	if !okA || !okB {
		return false
	}
	for i := range pa {
		if pa[i] != pb[i] {
			return pa[i] > pb[i]
		}
	}
	return false
}

// releaseParts splits X.Y.Z into its three numbers.
func releaseParts(v string) ([3]int, bool) {
	var parts [3]int
	fields := strings.Split(v, ".")
	if len(fields) != len(parts) {
		return parts, false
	}
	for i, f := range fields {
		n, err := strconv.Atoi(f)
		if err != nil {
			return parts, false
		}
		parts[i] = n
	}
	return parts, true
}

// labctlUpgrade is the command that upgrades the labctl at exe the way it was
// installed: the snowopslabs Homebrew cask keeps it under Caskroom/snowopslabs,
// and install.sh in the lab installs every other release build.
func labctlUpgrade(exe, root string) string {
	if resolved, err := filepath.EvalSymlinks(exe); err == nil {
		exe = resolved
	}
	if strings.Contains(filepath.ToSlash(exe), "/Caskroom/snowopslabs/") {
		return "brew upgrade snowopslabs"
	}
	return fmt.Sprintf("cd %s && ./install.sh", root)
}

// executable is the path of the running labctl, or "" when the OS cannot say.
func executable() string {
	exe, err := os.Executable()
	if err != nil {
		return ""
	}
	return exe
}

// devSkew is the warning for a development build of labctl, or "" when the
// build commit is the lab's checked-out commit. Without both commits the build
// cannot be checked, and the warning says so.
func devSkew(commit, head, root string) string {
	fix := fmt.Sprintf("  cd %s && make cli-install", root)
	if commit == "" || head == "" {
		return fmt.Sprintf("Warning: this labctl is a development build, so it cannot be checked against the lab in %s. "+
			"Rebuild it from that lab to be sure:\n%s", root, fix)
	}
	if strings.HasPrefix(head, commit) || strings.HasPrefix(commit, head) {
		return ""
	}
	return fmt.Sprintf("Warning: this labctl is a development build of commit %s, but the lab in %s is at commit %s, "+
		"so labctl may be older than the lab. Rebuild it:\n%s", shortCommit(commit), root, shortCommit(head), fix)
}

// isDevBuild reports whether a labctl version names a build rather than a
// release: "dev", a git-describe string ("1.4.0-4-ge74f3d4-dirty"), a bare
// commit or a pseudo-version.
func isDevBuild(version string) bool {
	return version == "dev" || strings.ContainsAny(version, "-+") || !strings.Contains(version, ".")
}

// describeCommit matches the commit that `git describe --always` appends to a
// development build's version, with or without a tag in front of it.
var describeCommit = regexp.MustCompile(`(?:^|-g)([0-9a-f]{7,40})(?:-dirty)?$`)

// buildCommit is the commit labctl was built from: the one in its version
// string, else the one the Go toolchain stamped into the binary, else "".
func buildCommit(version string) string {
	if m := describeCommit.FindStringSubmatch(version); m != nil {
		return m[1]
	}
	if info, ok := debug.ReadBuildInfo(); ok {
		for _, s := range info.Settings {
			if s.Key == "vcs.revision" {
				return s.Value
			}
		}
	}
	return ""
}

// shortCommit is the first seven characters of a commit id.
func shortCommit(c string) string {
	if len(c) > 7 {
		return c[:7]
	}
	return c
}

// addUserBinToPath puts ~/.local/bin, where setup-tools installs kubectl, helm
// and k3d on Linux and WSL, at the front of labctl's own PATH, so a tool it has
// just installed works before the user's shell has that directory. The user's
// PATH is kept in SNOWOPS_ORIGINAL_PATH so setup-tools can tell them to add it.
// Without a home directory there is nothing to add.
func addUserBinToPath() error {
	home, err := os.UserHomeDir()
	if err != nil {
		return nil //nolint:nilerr // no home directory means no ~/.local/bin to add
	}
	path := os.Getenv("PATH")
	if err := os.Setenv("SNOWOPS_ORIGINAL_PATH", path); err != nil {
		return fmt.Errorf("setting SNOWOPS_ORIGINAL_PATH: %w", err)
	}
	if err := os.Setenv("PATH", withUserBin(path, filepath.Join(home, ".local", "bin"))); err != nil {
		return fmt.Errorf("setting PATH: %w", err)
	}
	return nil
}

// withUserBin prepends dir to path unless it is already there.
func withUserBin(path, dir string) string {
	if slices.Contains(filepath.SplitList(path), dir) {
		return path
	}
	if path == "" {
		return dir
	}
	return dir + string(os.PathListSeparator) + path
}

func init() {
	rootCmd.PersistentFlags().StringVar(&projectDir, "project-dir", "", "project root directory (auto-detected if not set)")
	_ = rootCmd.PersistentFlags().MarkHidden("project-dir") // only fails for a flag that is not defined
	rootCmd.PersistentFlags().BoolVarP(&verbose, "verbose", "v", false, "enable debug-level logging (config load, script exec, API calls)")
	rootCmd.PersistentFlags().StringVar(&appOverride, "app", "", "the app to run this command against (default: APP_NAME)")
	_ = rootCmd.RegisterFlagCompletionFunc("app", completeNames(appNames)) // only fails for a flag that is not defined

	rootCmd.AddCommand(learnCmd())
	rootCmd.AddCommand(challengeCmd())
	rootCmd.AddCommand(validateCmd())
	rootCmd.AddCommand(resultsCmd())
}
