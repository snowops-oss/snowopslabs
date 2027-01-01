# Scenario catalog

Scenarios are declarative labs. Each installs a set of related tools,
configurations and dashboards so you can explore one platform-engineering
concept hands-on, then grades your work with machine-verifiable checks.

- **Writing one?** The full YAML reference is the
  [scenario schema](reference/scenario-schema.md), and the guided walkthrough is
  [your first scenario](authoring/first-scenario.md).
- **Running one?** The commands are in the
  [CLI reference](reference/cli/scenarios.md).

This page is the catalog of what ships in the repository.

## At a glance

Every scenario here is on the `kubernetes` track. Level and Time are the
scenario's `level` and `minutes`: how hard it is, and how long someone new to it
needs. Narrow the list with `labctl scenario list --level beginner` or
`--track`, or with the track and level pickers in the web UI
([Track, level and minutes](reference/scenario-schema.md#track-level-and-minutes)).
Docker memory is what a fresh lab needs to run the scenario on its own
([Resources](resources.md) explains running several at once).

The URLs on this page assume the ingress is on port 80. With rootless Docker it
is on 8080, and on WSL or in Codespaces a browser may need more:
[Lab URLs](getting-started/using-the-lab.md#lab-urls).

| Scenario | Area | Level | Time | What you practise | Docker memory |
|---|---|---|---|---|---|
| `observability-sre` | Observability | advanced | 45m | Wire traces through a collector, follow one request across logs, metrics and traces, and fire an SLO alert | 3.3 GB |
| `autoscaling-under-load` | Scaling | intermediate | 30m | Watch KEDA scale an app on Prometheus request rate through a spike and back | 2.7 GB |
| `cost-right-sizing` | Cost | intermediate | 30m | Read reserved against used in OpenCost and size requests to the measured peak | 2.4 GB |
| `llm-inference-serving` | Scaling | intermediate | 45m | Serve a small model with llama.cpp, size its memory from a burst, and scale it with KEDA on the request queue | 2.9 GB |
| `gitops-cicd` | Delivery | intermediate | 45m | Push to a Git repo Argo CD reconciles, then prove self-heal, prune and a broken release fixed in Git | 3.2 GB |
| `env-promotion` | Delivery | beginner | 30m | Build versioned images and promote one from dev to staging to prod | 2.4 GB |
| `mesh-traffic-management` | Networking | advanced | 40m | Run an Istio canary: weighted split, header-matched fault, STRICT mTLS | 2.8 GB |
| `gateway-api-migration` | Networking | advanced | 60m | Move a live shop from an Ingress to Gateway API: route, TLS, weighted split, cross-namespace grant, cut-over with no failed requests | 2.8 GB |
| `service-types` | Networking | beginner | 35m | Give five callers the Service each needs: ClusterIP, headless, NodePort, LoadBalancer, and one for a system outside the cluster | 3.3 GB |
| `kubernetes-network-policy` | Networking | intermediate | 45m | Turn six rules in plain words into standard NetworkPolicies, and correct the one that took the shop down | 2.6 GB |
| `cilium-network-policy` | Networking | intermediate | 45m | Read who talks to whom in Hubble, close a namespace, allow one HTTP method and path, and find the call you broke | 3.3 GB |
| `egress-by-domain-name` | Networking | intermediate | 35m | Allow an app one domain name while its address keeps moving, cover a family of names with a pattern, and close DNS as a way out | 3.2 GB |
| `cni-from-scratch` | Networking | advanced | 45m | Bring a cluster that has no network up yourself: install Cilium to a brief, prove traffic across nodes, retire kube-proxy | 2.5 GB |
| `pod-ip-exhaustion` | Networking | advanced | 45m | Find out why pods with a node get no network, work out a plan that fits, and move the nodes to a new range one at a time | 2.7 GB |
| `pod-traffic-encryption` | Networking | intermediate | 35m | Read a secret off the wire with tcpdump, then encrypt pod and node traffic with WireGuard and look again | 4.0 GB |
| `cluster-edge-routing` | Networking | advanced | 60m | Leave the cluster from one fixed address, and announce a Service to an outside router over BGP with the caller's address kept | 4.0 GB |
| `service-across-clusters` | Networking | advanced | 50m | Join a second Cilium cluster, share Services between the two, keep traffic at home and watch it fail over | 4.6 GB |
| `trace-dropped-packets` | Networking | advanced | 40m | Narrow a timeout down to one direction between nodes, capture the packet on both ends, and fix the rule that eats it at its source | 3.3 GB |
| `network-latency-metrics` | Networking | advanced | 45m | Time requests at both ends to tell a slow link from slow code, read why packets are dropped, and alert on both | 4.0 GB |
| `llm-inference-routing` | Networking | advanced | 45m | Put model servers in an InferencePool and let an endpoint picker route by queue length and prompt cache | 3.0 GB |
| `cluster-dns-routing` | Networking | intermediate | 35m | Forward a zone from CoreDNS, keep an old name alive with a rewrite, and see what ndots costs | 2.5 GB |
| `second-pod-network` | Networking | advanced | 35m | Give pods a second interface with Multus and macvlan, and keep DNS and the default route where they were | 3.3 GB |
| `mesh-service-identity` | Networking | intermediate | 35m | Require mesh certificates, refuse everything, then allow each caller one method on one path by its ServiceAccount | 2.9 GB |
| `mesh-access-logs` | Networking | intermediate | 35m | Turn on one sidecar's log for failures only, and tell three causes of a 5xx apart by their response flags | 3.0 GB |
| `trace-slow-hop` | Networking | intermediate | 40m | Trace one slow order through six services in Jaeger, repair a trace that breaks half way, and remove the delay it shows | 3.3 GB |
| `security-compliance` | Security | advanced | 60m | Take Kyverno policies from Audit to Enforce and issue a certificate with cert-manager | 3.1 GB |
| `secrets-management` | Security | intermediate | 35m | Rotate a Vault secret into a running pod through External Secrets, with no restart | 2.7 GB |
| `supply-chain-security` | Security | advanced | 50m | Scan an image with Trivy, sign it with cosign, and admit only signed images with Kyverno | 2.7 GB |
| `chaos-engineering` | Reliability | advanced | 45m | Run Chaos Mesh experiments from a hypothesis and fix the weakness they find | 3.2 GB |
| `event-driven-arch` | Data | advanced | 40m | Diagnose a Kafka consumer group falling behind and scale it to the partition count | 3.6 GB |
| `node-drain-drill` | Day-2 operations | intermediate | 25m | Write a PodDisruptionBudget and drain a node under live traffic | 3.0 GB |
| `cluster-upgrade-drill` | Day-2 operations | advanced | 60m | Roll worker nodes onto a new Kubernetes version one at a time under load | 2.9 GB |
| `backup-restore-drill` | Day-2 operations | intermediate | 30m | Back up and restore a namespace, and find where a manifest backup stops | 2.2 GB |
| `disaster-recovery` | Day-2 operations | intermediate | 40m | Back a namespace up with its volume, delete it, restore it with Velero, and measure what was lost and how long it took | 3.1 GB |

Faults to inject on top of a scenario are in the [fault library](incidents.md).

## How they work

A scenario is a directory under `scenarios/` containing a `scenario.yaml` that
declares its prerequisites (platform components and apps that must be running),
its components (Helm charts, manifests, dashboards, scripts), its checks, and
explore hints. The engine handles installation order, template resolution and
state tracking.

```bash
labctl scenario list                       # what is available, and what is active
labctl scenario info observability-sre     # description, prerequisites, components, hints
labctl scenario up observability-sre       # activate
labctl scenario verify observability-sre   # grade
labctl scenario down observability-sre     # deactivate
```

`scenario up` validates prerequisites, installs each component in order, marks
the scenario active and prints the explore tips. `scenario down` removes what it
installed. The web UI (`labctl ui`) does the same in one click.

---

## Available scenarios

### Observability & SRE (`observability-sre`)

**Category:** observability

**What it stages:**
- Loki (log aggregation, `grafana-community/loki`): adopted when the platform already installed it
- Grafana Alloy as the log shipping agent (`alloy-logs`, one pod per node)
- Tempo (trace backend, `grafana-community/tempo`)
- Grafana Alloy (OTLP trace **collector**: the app exports here, Alloy forwards to Tempo)
- Alerting rules (PrometheusRule CRDs: error rate, latency, memory saturation, CPU throttling, readiness)
- Three dashboards: Golden Signals (with a Tempo traces panel), an SLO dashboard, and a Log Explorer

**What it deliberately does not do:** wire the application to the collector.
That is objective 1, and a stage that performs it leaves a check asserting what
the stage just set. The `reset-tracing-wiring` component runs
`disable-tracing.sh` on activation *and* on teardown, so every run starts
unwired and ends clean.

**The drill:**
1. Wire the app to Alloy - `kubectl set env deployment/<app> OTEL_EXPORTER_OTLP_ENDPOINT=...`
   (or run `scripts/enable-tracing.sh`). The app never learns which trace backend
   is behind the collector.
2. Drive real load with k6: `labctl traffic start --profile steady --rps 25`.
3. Follow one request across all three signals - Loki gives a `trace_id`, Grafana
   turns it into a jump to that trace in Tempo.
4. Break readiness on purpose and take `PodNotReady` from inactive to firing.

**Prerequisites:**
- Platform: ingress, monitoring/metrics, monitoring/grafana
- Apps: the bound workload, which must declare `prometheus-metrics`,
  `otlp-tracing` and `readiness-toggle`

**Checks (11):** six guard the stack labctl stands up (Loki, Alloy log shipping, Tempo,
Alloy, the PrometheusRule's `release` label, Grafana). Five grade the drill and
are `pending` until it is done: the app is under real load, it exports to the
collector, spans arrived in Tempo, its logs are queryable in Loki and carry
trace ids, and an alert from this scenario actually fired.

The pairing matters. `app-exports-traces-to-collector` reads the environment
variable and gives the exact command to fix it; `traces-arrived-in-tempo` reads
Tempo. An endpoint can be set on a Deployment that never sends a span (wrong
port, collector down, no traffic) and all of those pass the setting check.

**Traps this scenario encodes:**
- **History satisfies an unwindowed query.** Tempo and Loki retain what a
  previous run produced, so a check that asks "are there spans?" is green the
  moment the lab has ever done this exercise. Both script checks bound their
  queries to a recent window (`LOOKBACK_SECONDS`, default 900). Tempo filters at
  block granularity, so this rules out a run from yesterday rather than one from
  ten minutes ago.
- **Two of the six alert rules could never fire.** They referenced
  `container_spec_memory_limit_bytes` and
  `container_cpu_cfs_throttled_seconds_total`, neither of which exists on k3s or
  kind. The limit now comes from `kube_pod_container_resource_limits`
  (kube-state-metrics) and throttling from the ratio of
  `container_cpu_cfs_throttled_periods_total` to `container_cpu_cfs_periods_total`.
  A rule with a dead expression reports `health: ok` and stays `inactive` forever.
- **Tempo's HTTP API listens on 3200, not 3100.** A Grafana datasource on the
  wrong port fails every query and looks exactly like "no traces were recorded".
  The check scripts query *through Grafana's datasource proxy* for this reason:
  probing Tempo directly would pass with a broken datasource, which is the path
  the learner actually clicks.

Load is generated with k6 (`labctl traffic start`), not a curl loop, so latency
changes show as queueing at a constant arrival rate. See runbook
[R13](runbooks/R13-observability-pipeline.md) for the end-to-end validation.

**Explore after activation:**
- Golden Signals dashboard: `http://grafana.snowops.localhost/d/observability-sre`
- Explore > Loki > `{namespace="<workload-ns>"} | json`: expand a line, click its `trace_id`
- Explore > Tempo > search by `service.name`
- Check alerts: Prometheus > Alerts, or `kubectl -n monitoring get prometheusrules`

---

### GitOps & CI/CD (`gitops-cicd`)

**Category:** delivery

**What it deploys:**
- A Git server in the cluster (namespace `gitops`), serving a bare repo over
  `git://` on a PVC, seeded with two paths: `demo/` (a working release) and
  `broken/` (a release that cannot become healthy)
- ArgoCD: adopted from the `gitops/argocd` platform component, never a second
  copy of it
- Two ArgoCD Applications, each watching one of those paths, both with automated
  sync, prune and self-heal
- ServiceMonitors for ArgoCD's three metrics endpoints, and a Grafana dashboard
  (`gitops-delivery`) plotting sync and health state

**Prerequisites:**
- Platform: ingress, gitops/argocd, monitoring/metrics, monitoring/grafana
- Apps: none

**Checks (10).** Six are always enforced; four are the drill, and each one grades
an objective that used to be described and never tested:

| Pending check | What it proves |
|---|---|
| `learner-pushed-a-revision` | `demo/deployment.yaml` at HEAD declares something other than the seed commit did |
| `self-heal-observed` | ArgoCD scaled the Deployment back **from** a replica count Git has never declared |
| `prune-removed-a-resource` | `demo/service.yaml` is absent from Git **and** the Service is gone from the cluster |
| `broken-app-repaired` | the `gitops-broken` Application is Synced **and** Healthy |

**The drill:** clone the in-cluster repo over a port-forward, change the declared
image tag and replica count, push, and watch ArgoCD reconcile it. Then prove the
three things that separate GitOps from `kubectl`: scale the Deployment by hand
and be reverted, delete a manifest from Git and watch the resource leave, and
repair the deliberately-broken release - in Git, because `kubectl set image` is
reverted within seconds.

**Explore after activation:**
- Open the ArgoCD dashboard at `http://argocd.snowops.localhost` (admin / the password
  from `kubectl -n argocd get secret argocd-initial-admin-secret`)
- `kubectl -n gitops port-forward svc/git-server 9418:9418`, then
  `git clone git://127.0.0.1:9418/platform.git`
- Edit `demo/deployment.yaml`, push, and force a sync rather than waiting for
  the ~3 minute poll

> **`Synced` does not mean `working`.** `gitops-broken` syncs perfectly, its
> manifests are valid YAML, and is still `Degraded`, because the image tag in
> them does not exist. Sync status is a statement about your pipeline; health
> status is a statement about your release. Telling them apart is objective 7.

> **Self-heal is graded from the event trail, not from catching it live.** The
> revert lands in a couple of seconds, ArgoCD appends no `.status.history` entry
> for it, and `argocd_app_sync_total` resets when the controller restarts. What
> survives is a `ScalingReplicaSet` event scaling *from* a count Git never
> declared *to* the count it does, which a rolling update cannot produce, since
> its own steps only move between declared counts.

> **Do not compare `.status.sync.revision` with repo HEAD.** It is the revision
> ArgoCD last *compared at*, so it lags behind HEAD after a commit to a path the
> Application does not watch, and jumps past the last commit that touched its own
> path after the next sync. Both comparisons produce a check that is red for
> reasons the learner did not cause.

> The Git daemon is unauthenticated, which is what makes the loop performable in
> a lab. It is the one thing here that must not be copied into a real cluster.

---

### Security & Compliance (`security-compliance`)

**Category:** security

**What it deploys:**
- Kyverno 3.9.0 (admission controller, via Helm)
- cert-manager v1.21.1 (via Helm) plus the lab CA chain: `selfsigned-issuer` →
  `lab-ca` → `lab-ca-issuer`
- 4 Kyverno ClusterPolicies, all shipped in **Audit** so activation disrupts
  nothing: promoting them is the drill:
  - `deny-privilege-escalation`
  - `require-non-root-user`
  - `require-resource-limits`
  - `disallow-latest-tag`
- Default-deny NetworkPolicies for the the bound workload namespace, plus the allowances a
  real workload needs: DNS, intra-namespace, mesh control plane, ingress and
  scraping
- `legacy-reporter`: a stand-in vendor workload violating three of the four
  policies, which the learner must exempt rather than fix
- Security Grafana dashboard (`/d/security-compliance`): policy violations by
  mode and by policy, certificate expiry, admission latency

**Prerequisites:**
- Platform: ingress, monitoring/metrics, monitoring/grafana
- Apps: go-api

**What you do** (four graded tasks, shown as PENDING until you complete them):
1. Read the policy report, then remediate the **workload** so it satisfies every
   policy - `kubectl -n <workload-ns> get policyreports -o wide`
2. Promote the two Pod Security policies Audit → Enforce, and prove the webhook
   now rejects a root Pod with `kubectl apply --dry-run=server`
3. Triage the one you cannot fix: exempt `legacy-reporter` with a **label-scoped**
   `PolicyException`. The grading checks the scope - an exception matching the
   namespace instead of the label fails it
4. Issue the `go-api-tls` Certificate from `lab-ca-issuer`, wire it onto the
   Ingress, and prove the lab-signed leaf is what answers the TLS handshake

Order matters: promoting to Enforce before the workload is compliant rejects
go-api's own next rollout, which is exactly why Audit mode exists.

**Explore after activation:**
- `labctl scenario info security-compliance`: twelve numbered commands walk the
  whole drill
- Security dashboard at `http://grafana.snowops.localhost/d/security-compliance`
- Prove isolation: a pod in another namespace gets HTTP 000, while the ingress
  path still returns 200

**Traps this scenario documents:**
- A Kyverno `pattern` asserts on the path you wrote. `runAsNonRoot` set at
  **pod** level does not satisfy a pattern written against the **container**
  securityContext.
- Default-deny **egress** starves an injected mesh sidecar of istiod, so every
  new pod sits at 1/2 Running with the app container healthy - the
  `allow-mesh-control-plane` rule is what prevents it.
- Kyverno's CRD storage-version migration hook fails on upgrade
  (`Error: Unauthorized`), so it is disabled in the platform values; see
  [R05](runbooks/R05-platform-components.md).
- `features.policyExceptions` has two switches. `enabled: true` alone leaves
  `namespace: ''`, which restricts exceptions to a single unnamed namespace - the
  feature reads as on while every exception is silently ignored. The platform
  values set it to `'*'`.
- A `PolicyException`'s `ruleNames` must list the `autogen-` variants too, or the
  Pod is exempt while the Deployment that creates it is still rejected.

---


> **What NetworkPolicy actually enforces on k3d: measured, 2026-09-09.**
> Default-deny is real for ordinary pod-to-pod traffic: with `default-deny-all`
> in place a pod in `default` gets `curl` exit code `000`, and with no policies
> at all the same probe gets `200`. But **traffic from the ingress controller and
> from Prometheus reaches the workload whether or not a rule admits them** - both
> kept working with only `default-deny-all` applied. In testing, adding a
> well-formed `namespaceSelector` ingress allow did not re-open a blocked
> pod-to-pod flow either. So `allow-ingress-traffic` and `allow-monitoring-scrape`
> are correct Kubernetes and belong in the manifest, but their effect is not
> demonstrable on this runtime; the deny is. The root cause has not been isolated
>, likely source-NAT or a k3s NetworkPolicy controller limitation, and is
> tracked as open.

> **`namespace-isolation-enforced` now proves enforcement, not just correctness.**
> Reading the policy set shows the rules are *written* right and says nothing
> about whether the CNI applies them, and a cluster that ignores NetworkPolicy
> entirely passes every YAML assertion while the scenario teaches nothing. The
> check ends by opening a connection from a pod outside the namespace and
> requiring it to be refused. Verified both ways: `200` with the policies
> removed, `000` with them in place.

### Chaos Engineering (`chaos-engineering`)

**Category:** reliability

**What it deploys:**
- A `ServiceMonitor` for the Chaos Mesh controller-manager: the chart ships
  none, and its `prometheus.serviceMonitor` values key is silently ignored
- A `PodDisruptionBudget` for the workload (`minAvailable: 1`), deliberately
  against a single-replica Deployment
- A staging script that puts the shared workload **back to one replica** and
  clears any chaos objects an earlier run left behind, so the drill's premise
  actually holds; teardown restores the replica count it found
- A chaos Grafana dashboard: active/total experiments, PDB disruptions allowed,
  restarts, request rate, latency, CPU/memory, OOMKills
- Six Chaos Mesh experiments as **snippets**, applied one at a time by the
  learner: pod-kill, pod-failure, network-partition, network-delay, cpu-stress,
  memory-stress

Chaos Mesh itself is a **platform prerequisite** (`chaos/chaos-mesh`), not a
scenario component: its installer picks the containerd socket per `PROFILE` and
publishes the dashboard ingress, neither of which a scenario helm component can
do. Install it with `labctl platform up chaos/chaos-mesh`.

**Prerequisites:**
- Platform: ingress, monitoring/metrics, monitoring/grafana, chaos/chaos-mesh
- Apps: go-api

**The drill:** three checks start PENDING and only pass on the learner's work:
`chaos-experiment-was-run` (inject a failure), `workload-survives-pod-loss`
(scale out until the PDB reports `disruptionsAllowed >= 1`), and
`blast-radius-contained` (re-run the same experiment against the hardened
service and show the outage is gone). Measured on a k3d lab at 20 rps: a
pod-kill at one replica takes the request rate to **zero** for about ten
seconds; at three replicas the rate never leaves the floor.

**Explore after activation:**
- Chaos dashboard at `http://grafana.snowops.localhost/d/chaos-engineering`
- Chaos Mesh UI at `http://chaos.snowops.localhost`
- Load with `labctl traffic start --app <app> --profile browse --rps 20`, never a curl loop
- Run one experiment: `bash scenarios/chaos-engineering/scripts/inject.sh pod-kill --app <app> --namespace <namespace>`
  (with no argument it lists what is available)

**Traps this scenario documents:**
- `minAvailable: 1` on a one-replica Deployment can never be satisfied, so the
  PDB reports `disruptionsAllowed 0` / `InsufficientPods` and blocks every node
  drain while doing nothing about involuntary failures. Scaling out is the fix.
- The experiment gauge is `chaos_controller_manager_chaos_experiments` with
  lowercase phases (`running`, `finished`), not `chaos_mesh_experiments`; the
  experiment's own namespace arrives as `exported_namespace` because the scrape
  target's `namespace` label wins. See
  [R13](runbooks/R13-observability-pipeline.md).
- go-api's `http_server_request_duration_seconds` is **handler** time, so it stays flat
  at ~4ms under a 300ms `NetworkChaos` delay. Network faults are only visible
  client-side: on the k6 panels and with `curl -w time_starttransfer` through
  the ingress.
- **The network experiments must reach the load generator.** k6 runs in the
  `traffic` namespace and calls the Service directly, never crossing Traefik.
  With only `traefik` as the target, k6's p99 stayed under 1ms through the
  300ms delay and k6 saw no failures through the partition, so
  `network-delay` and `network-partition` target both namespaces. On a kind
  lab k6's p99 then reads about 350ms under the delay, and the partition
  fails k6's requests.
- A `network-partition` leaves the pod `1/1 Ready` with perfect pod metrics
  while every request from k6 and through the ingress fails. It cuts every
  replica off from the load, so the request rate that
  `blast-radius-contained` grades falls to near zero (0.3/s from 20/s on a
  kind lab) on any number of replicas, and the check counts that as an
  outage. It grades the pod-kill re-run, so explore the partition after it
  passes.
- Chaos Mesh's memory stressor takes stress-ng byte format (`256MB`), not a
  Kubernetes quantity - `256Mi` is rejected by the validating webhook.
- **`chaos-experiments.yaml` is the one manifest the scenario never installs**,
  on purpose: applying all six at once makes the blast radius unattributable. But
  the engine only renders templates in files it installs, so nothing resolves its
  `{{.WorkloadName}}` / `{{.WorkloadNamespace}}` - `kubectl apply -f` on it fails
  with `namespaces "{{.WorkloadNamespace}}" not found`. `scripts/inject.sh`
  renders the binding and applies exactly one experiment by label.
- **A pod-kill outage is invisible at a one-minute resolution.** The service is
  gone for roughly ten seconds; sampled with `[15m:1m]` the floor never reaches
  zero and a "did it stay up" check passes on a single replica. Use a 30s
  sub-interval.
- **Measuring blast radius must start at the hardening**, not a fixed window
  back. The flatline on one replica *was* the first experiment working; counting
  it in the second measurement fails the learner for doing the drill correctly.

> **The client's view is now on the dashboard.** Every original panel read the
> app's own metrics, which cannot record a request the app never received, so
> the two failure modes the scenario calls out as invisible really were. Two k6
> panels (`k6_http_req_failed_rate`, `k6_http_req_duration_p99`) show failures
> and latency as a caller experiences them, next to the app's own numbers.

---

### Autoscaling Under Load (`autoscaling-under-load`)

**Category:** scalability

**What it deploys:**
- A Grafana dashboard (replicas vs RPS, p99 vs p50, tail amplification)

**What you do:** apply the KEDA `ScaledObject` yourself from the snippet in
`labctl scenario info`: declaring metric-driven autoscaling is the skill the
scenario exists to teach, then drive the spike and watch it react. Until you
do, `verify` reports those steps as PENDING rather than failed.

**Prerequisites:**
- Platform: ingress, monitoring/metrics, monitoring/grafana, autoscaling/keda
- Workload capabilities: `prometheus-metrics`

**Checks (6):** KEDA operator ready, ScaledObject present, KEDA HPA created,
workload scaled above its floor, latency did not degrade (p99/p50 under the
`MaxTailAmplification` knob), no errors under load.

The scale check reads the **autoscaler's** replica count, not the Deployment's,
so a hand-run `kubectl scale` does not satisfy it.

None of the checks encodes how fast one runtime is, so the scenario runs
unchanged against another application - `--app <name>`.

**Explore after activation:**
- Drive the spike: `labctl traffic start --profile spike --rps 10`
- Watch scaling: `kubectl -n <workload-ns> get hpa keda-hpa-<workload> -w`
- Verify post-spike: `labctl scenario verify autoscaling-under-load`


---

### LLM Inference Serving (`llm-inference-serving`)

**Category:** scalability

**What labctl stages:**
- The `llm-serving` namespace, cleared of anything an earlier run left, and a
  run marker the checks measure their windows from
- A ServiceMonitor that scrapes the model server's `/metrics` every 10 seconds
  once you deploy it
- A Grafana dashboard (`llm-inference-serving`): replicas against the request
  queue, memory per pod against the limit, and the completions and latency k6
  saw

**What you do:** all of the serving work. Deploy llama.cpp's server
(`ghcr.io/ggml-org/llama.cpp:server-b13004`, CPU) with SmolLM2-135M-Instruct
(Q4_K_M, about 100 MiB): an init container downloads the model from a pinned
Hugging Face revision and checks its sha256. Get a completion through the
Service. Drive a burst of completions with `labctl traffic start --profile
completion`, read the peak working set, and set the memory request and limit
from it. Then write a KEDA ScaledObject that scales on
`llamacpp:requests_deferred` and `llamacpp:requests_processing`, drive another
burst, and watch it scale out and come back to one replica.

**Prerequisites:**
- Platform: ingress, monitoring/metrics, monitoring/grafana, autoscaling/keda

**Checks (6):** KEDA operator ready · a POST to `/completion` through the
Service returns generated text · Prometheus has the queue metric from a
running server pod · the memory request is at least half the measured peak and the limit sits above
it, within four times it, and the pods running those settings took a burst
with no OOMKill · a ScaledObject scales the Deployment from a floor of at least
one with a prometheus trigger on the llama.cpp queue, with no CPU or memory
trigger and no other HPA · over this run the KEDA HPA asked for more than the
floor while requests waited in the queue, the Deployment ran more than the
floor, and it is back at the floor.

The first is lab health; the rest are `pending` until you do the work. Each
replica serves one request at a time (`--parallel 1 --threads 1`), so a burst
builds a queue, and the queue is what the autoscaler reads. A CPU trigger, a
plain HPA, a paused ScaledObject, or a fixed replica count that copes with the
burst all fail the scaling checks. The memory check counts OOMKills only on pods of the current
ReplicaSet, so an OOMKill under an earlier, smaller limit does not count
against the one you set.

**Explore after activation:**
- Drive a burst: `labctl traffic start --profile completion --rps 1 --target http://llm.llm-serving.svc.cluster.local:8080/completion`
- Read the queue: `kubectl -n llm-serving exec deploy/llm -c server -- curl -s localhost:8080/metrics | grep requests_`
- Watch scaling: `kubectl -n llm-serving get hpa keda-hpa-llm -w`
- Grade the run: `labctl scenario verify llm-inference-serving`

---

### Multi-Env Promotion (`env-promotion`)

**Category:** delivery

**What it deploys:**
- Three namespaces (`env-dev`, `env-staging`, `env-prod`) each running the same
  workload pinned to an explicit image tag, plus an `env-metadata` ConfigMap
  recording the tag each environment declares

**What you do:** build a new immutable tag, deploy it to dev only, then promote
it forward with `kubectl set image` and `kubectl rollout status`, and roll a bad
promotion back with `kubectl rollout undo`. There is deliberately no
`labctl env promote`: promotion *is* those kubectl verbs, and labctl's job is to
build the three environments and grade the result
([R06](runbooks/R06-multi-env-promotion.md)).

- A Grafana dashboard (`/d/env-promotion`) showing which tag each environment
  asked for, whether its rollout converged, and the ReplicaSet count that is
  `kubectl rollout history` as a graph

**Prerequisites:**
- Platform: ingress, monitoring/metrics
- Workload capabilities: none beyond the base contract

**Checks (9):** three namespaces exist, the workload runs in each, a newer
release reached prod, every environment's running image matches its declared tag
(compared on the full image reference, not just the tag) and **a rollback was
exercised**.

The rollback check grades the one trace a rollback leaves that rolling forward
cannot: prod serving a ReplicaSet *older* than the newest it has created. Rolling
forward always creates a new ReplicaSet; coming back re-activates an existing one
and bumps its revision. It does not care whether you used `rollout undo` or set
the image back by hand, because those are the same operation.

**Explore after activation:**
- Compare all three: `for e in dev staging prod; do curl -s <workload>-$e.<domain>/version; done`
- Promote: `kubectl -n env-staging set image deploy/<workload> <workload>=<workload>:v1.1.0`
- Then the recovery drill: ship prod a tag nobody built
  (`<workload>:v9.9.9`), verify (spec says v9.9.9, the rollout never converges,
  the pods still serve the old tag, and `verify` reports all three), then
  `kubectl -n env-prod rollout undo deploy/<workload>`

> **Read `image_spec`, not `image`:** the lab builds each version as both
> `vX.Y.Z` and `:latest`, so those tags share a digest and the kubelet reports
> whichever it resolved - commonly `docker.io/library/<workload>:latest` for a pod
> that correctly requested `<workload>:v1.1.0`. The consistency check compares
> pod `.spec` for the same reason.

> **Teardown removes the versioned images it built** and deliberately leaves
> `:latest` alone - that is the tag every other scenario's workload runs on.
> Copies already imported into the cluster's image store stay there until the
> node is replaced; the teardown says so rather than implying a clean slate.

---

### Mesh Traffic Management (`mesh-traffic-management`)

**Category:** networking · **Mesh provider:** Istio

**What labctl stages:**
- The namespace enrolled into the mesh (`istio-injection=enabled`) and its
  deployments restarted, so pods actually get a sidecar
- Two versions of the workload (v1, v2) behind one Service, distinguished by
  `APP_VERSION` so `/version` reports which subset served a request
- A `DestinationRule` mapping the `version` label to subsets
- A **meshed** k6 load client, so the mesh has traffic to shape and report
- A Grafana dashboard (`mesh-traffic`): split by version, v2 share, latency
  percentiles, mTLS coverage

**What you do:** all three objectives. Nothing installs the routing for you:
apply the weighted `VirtualService`, then the header-matched latency fault, then
the STRICT `PeerAuthentication`. Until you apply the first one, the Service
round-robins both subsets at roughly 50% and the split check fails.

**Prerequisites:**
- Platform: ingress, mesh/istio, monitoring/metrics
- Apps: the bound workload

**Checks (6):** istiod ready · every canary pod carries an `istio-proxy` sidecar
· v2's share stays above a 2% floor · and below 30% (versus ~50% for unrouted
round-robin) · v2 p99 latency shows the injected delay · an unmeshed plaintext
client is refused.

The two share checks are the bounds of one band, so each names a distinct
failure: rolled back to weight 0, and not routed at all.

The last four are `pending` - they are the drill, not the setup. The sidecar
check is a guard: without it, a namespace that was never enrolled grades as a
complete success while every routing rule sits inert.

**Explore after activation:**
- Grafana → the `mesh-traffic` dashboard: v2 share should fall from ~50% to ~10%
  the moment your `VirtualService` lands
- Promote the canary by shifting the weights (90/10 → 50/50 → 0/100) and
  re-applying
- Confirm mTLS: `kubectl -n <workload-ns> get peerauthentication <app>-mtls -o jsonpath='{.spec.mtls.mode}'`

> **Why the fault is header-matched.** An Istio fault applies to a whole
> `HTTPRoute`, so inside one weighted route there is no way to delay v2 and not
> v1. Matching `x-canary: always` first gives the canary traffic a route of its
> own, which is also how you would rehearse a slow release against opted-in
> testers. Istio takes the first match in `spec.http`, so that route must sit
> above the weighted one.

---

### Ingress to Gateway API Migration (`gateway-api-migration`)

**Category:** networking · **Gateway provider:** Envoy Gateway

**What labctl stages:**
- The shop in namespace `gw-shop`: `shop-v1` and `shop-v2`, two releases of the
  workload that answer `/version` differently, and `ops-report`, a service owned
  by another team in namespace `gw-ops`
- An `Ingress` that serves `shop.<domain>/shop/` and strips `/shop` with the
  active ingress controller's own mechanism: a stripPrefix `Middleware` on
  Traefik, a regex rewrite annotation on ingress-nginx
- A k6 client that sends 5 requests a second to the shop through the Ingress and
  counts every answer by edge and by backend version
- A Grafana dashboard (`gateway-migration`): requests and failures by edge, and
  the split by version

**What you do:** all of it. Envoy Gateway runs beside the ingress controller as a
platform prerequisite and its Gateways get a ClusterIP Service, so nothing takes
ports 80 and 443 from the ingress. You write the Gateway and HTTPRoute that match
the Ingress, add an HTTPS listener whose certificate the lab CA signs, split
traffic 80/20 between the two releases, route `/ops` to a Service in another
namespace until the Gateway refuses it and then grant it, move the client to the
Gateway, and delete the Ingress.

**Prerequisites:**
- Platform: ingress, monitoring/metrics, gateway, security/tls/cert-manager
- Apps: the bound workload

**Checks (10):** Envoy Gateway ready · the shop pods ready · the client's requests
reach Prometheus · the Gateway is Programmed · a request to the Gateway's own
Service gets `/shop/version` for the shop host and a 404 for any other host · a
client that trusts only the lab CA completes HTTPS · 200 requests through the
Gateway split between 20 and 60 on v2 · the `/ops` route resolves through a
ReferenceGrant, the Service still lives in `gw-ops`, and a request reaches it ·
the client's failed-request ratio over the whole run is under 0.1% once it sends
to the Gateway · no Ingress is left.

The first three are lab health. The rest are `pending`: they are the migration.
Every route check sends its request to the Gateway's own Service, so an
HTTPRoute that exists while the Ingress still carries the traffic does not pass.
The failed-request count covers the run from activation, so deleting the Ingress
before the Gateway serves, or moving the client before the route works, stays on
the record until you start a clean run with `labctl scenario up
gateway-api-migration --force`. That puts the Ingress back and the client on
it, and keeps your Gateway, routes and certificate, so you redo only the
cut-over.

**Ingress providers:** the scenario works with `INGRESS_PROVIDER=traefik` (the
k3d default) and `INGRESS_PROVIDER=nginx`: it stages the Ingress in the form the
active controller understands, and the Gateway side is the same. Any other
ingress class stops activation with a message naming the two it supports.

**Explore after activation:**
- Grafana → the `gateway-migration` dashboard: the ingress line carries the
  traffic until you change the client's `EDGE`, then the gateway line takes over
- Find the Service Envoy Gateway made for the Gateway:
  `kubectl -n envoy-gateway-system get svc -l gateway.envoyproxy.io/owning-gateway-name=shop`
- Read why a route is refused: `kubectl -n gw-shop describe httproute ops`

---

### Five Callers, Five Kinds of Service (`service-types`)

**Category:** networking · **Network plugin:** Cilium

Needs `PROFILE=kind` and `CNI_PROVIDER=cilium`.

**What labctl stages:**
- Namespace `svc-shop`: `catalog`, `search` (a StatefulSet), `stock` and `web`,
  none of them behind a Service, and `storefront`, which calls them
- One container beside the cluster, on the nodes' Docker network: it is the
  billing system, the stock scanner and the customers
- The ConfigMap `callers`: who calls what, from where, and the addresses you need

**What you do:** give each caller the Service it needs and no more: a ClusterIP
for catalog, a headless Service that names each search pod, a NodePort for a
device that only knows the nodes, a LoadBalancer with an address pool and an L2
announcement for customers, and a Service without a selector, with an
EndpointSlice you write, for the billing system outside.

**Checks (6):** Cilium is ready · storefront reaches both catalog pods, and
nothing outside was opened for it · each search pod answers to its own name · the
scanner gets stock on port 30080 of every node · a customer who never called
before reaches web on one address of the assigned range · storefront reaches the
billing system by name.

`labctl scenario down` removes the container, the address pool and the
announcement policy.

---

### Write Network Policies from a List of Rules (`kubernetes-network-policy`)

**Category:** networking

Runs on any k3d or kind lab. Both come with a network plugin that enforces
policies.

**What labctl stages:**
- Namespace `rules-shop`: `web`, `api` and `db`, each with a metrics port, and
  the policy `ops-metrics` that took the shop down last night
- Namespaces `rules-ops` (a scraper and a toolbox) and `rules-partner` (another
  team's pod, with the scraper's label)
- Three containers beside the cluster, on the nodes' Docker network: a bank with
  two servers in use and one retired
- The ConfigMap `rules`: who may call whom, in six sentences

**What you do:** close the namespace in both directions and keep DNS, then open
each call the rules name: customers from anywhere to `web`, `web` to `api`, `api`
to `db`, one pod of the ops team to the metrics, and `api` to the bank's network
without the retired server. The ops team's policy lists a namespace and a label
as two items where one was meant, and you correct it. A script prints who reaches
whom, so you can see what each policy changed.

**Checks (6):** the shop runs · a new pod that no rule names can look up a name
and nothing else, and nobody reaches it · anyone reaches `web` on 8080 only ·
`web` calls `api`, `api` calls `db`, and nothing goes another way · the scraper
reads every metrics port, and neither its neighbour nor a pod elsewhere with the
same label does · `api` reaches the bank's servers but not the retired one.

`labctl scenario down` removes the namespaces and the containers.

---

### Network Policy with Cilium and Hubble (`cilium-network-policy`)

**Category:** networking · **Network plugin:** Cilium

Runs on a cluster built with Cilium: set `PROFILE=kind` and `CNI_PROVIDER=cilium`
in `.env` ([Network plugin](runtime-profiles.md#network-plugin)).

**What labctl stages:**
- Namespace `np-shop`: the orders service with an API on 8080 and a stock feed on
  9090, the storefront, and `stock-sync`, a client nobody wrote down
- Namespace `np-other`: another team's crawler, which reads the same orders API
- Hubble's flow metrics in Prometheus and a Grafana dashboard
  (`cilium-network-policy`) of requests, drops and refusals

**What you do:** read the flow log, deny all traffic in and out of the namespace
while DNS keeps working, let the storefront `GET /orders` and have Cilium answer
403 to any other method or path, then find the call your policies broke in
Hubble's drops and allow that call and no more.

**Prerequisites:**
- Platform: network/cilium, ingress, monitoring/metrics, monitoring/grafana

**Checks (7):** Cilium and the shop are ready · Hubble's metrics reach
Prometheus · the crawler and a pod with no policy of its own are refused, and
that pod can still resolve names · the storefront gets 200 for `GET /orders` and
403 for the rest · stock-sync reads its feed and nothing else · refused traffic
shows in Prometheus.

Every refusal is checked next to a request that must succeed, so a service that
is down does not pass as a closed one.

---

### Allow a Domain, Not an Address (`egress-by-domain-name`)

**Category:** networking · **Network plugin:** Cilium

Needs `PROFILE=kind` and `CNI_PROVIDER=cilium`.

**What labctl stages:**
- Namespace `egress-shop`: `checkout`, which logs four calls every three seconds,
  and the `ledger` it needs
- One container beside the cluster that serves a payment provider and a tracker
  from the same block of addresses, and moves their names every 20 seconds
- A server block in the cluster's CoreDNS configuration for their two domains

**What you do:** write one `CiliumNetworkPolicy` that lets checkout reach its
ledger and the provider by name, read in Cilium's DNS cache where the allowed
addresses come from, cover every region of the receipt store with a pattern, and
let checkout look up the names it needs and no others.

**Checks (5):** Cilium is ready · checkout reaches the provider at three
addresses in a row, and its ledger · the tracker is out of reach by name and by
address · the receipt store answers in both regions · a lookup of any other name
is refused.

`labctl scenario down` removes the container and the server block.

---

### Install the Network Plugin Yourself (`cni-from-scratch`)

**Category:** networking · **Network plugin:** yours to install

Runs on a cluster that has none: set `PROFILE=kind`, `CNI_PROVIDER=none` and
`AGENTS=2` in `.env`. On any other cluster the scenario stops before it changes
anything. `labctl start` stops after it has built such a cluster; go on with
`labctl scenario up cni-from-scratch`.

**What labctl stages:** a web app with a replica for each worker, a client, and
the ConfigMap `network-brief` in namespace `net-lab`: which pod range to use, how
many addresses each node gets, and that kube-proxy is to go. All pods wait.

**What you do:** read from a node why it is `NotReady`, install Cilium with Helm
to the brief, prove that pods reach each other across nodes and by Service name,
delete kube-proxy and clear the iptables rules it leaves.

**Checks (4):** every node is Ready and CoreDNS runs · each node holds a /25 of
the range and its pods use it · the client reaches the web pod on each worker and
the Service by name · no kube-proxy and none of its Service rules on any node,
while a cluster IP and a node port still answer.

`labctl scenario down` removes Cilium from the cluster and its nodes and puts
kube-proxy back, so you can start again from a cluster without a network.

---

### The Nodes Are Out of Pod Addresses (`pod-ip-exhaustion`)

**Category:** networking · **Network plugin:** none, the drill brings its own

Needs `PROFILE=kind`, `CNI_PROVIDER=none` and `AGENTS=2`. It runs alone.

**What labctl stages:**
- Cilium with a /28 block of pod addresses for each node
- Namespace `ip-lab`: `web`, scaled from 2 pods to 30, and a client
- The ConfigMap `network-brief`: the range in use, the range you may have, and
  what has to fit

**What you do:** see that the stuck pods have a node but no address, work out a
block size and a range from pods per node and the number of nodes, change
Cilium's values and see that nothing moves, then take the nodes to the new range
one at a time and start the pods left behind again.

**Checks (3):** every node holds a block of the new range that fits 110 pods, and
the range fits 200 nodes · all 30 pods run, and no pod in the cluster has an old
address · the client reaches web on each worker, and by name.

`labctl scenario down` removes Cilium, so the cluster has no network again.

---

### Encrypt Pod and Node Traffic (`pod-traffic-encryption`)

**Category:** networking · **Network plugin:** Cilium

Needs `PROFILE=kind`, `CNI_PROVIDER=cilium` and `AGENTS=2`.

**What labctl stages:** two calls a second between the two workers in namespace
`enc-bank`, each with a marked header: `teller` to `ledger` between pods, and
`backup-agent` to `vault` between host-network pods, which use the nodes' own
addresses.

**What you do:** capture the wire and read both headers in clear text, turn on
WireGuard in the running Cilium release, find that the host-network header is
still readable, and turn on node encryption too.

**Checks (5):** Cilium and the ledger are ready · an eight-second capture on the
teller's node holds WireGuard packets and not the teller's header · every agent
has a peer for each other node · the same capture for the host-network call.

A capture counts only when the client's calls are answered and packets were seen,
so a broken call does not pass as an encrypted one. `labctl scenario down` puts
Cilium back to the lab's settings.

---

### Cluster Edge: Fixed Exit Address and BGP (`cluster-edge-routing`)

**Category:** networking · **Network plugin:** Cilium

Needs `PROFILE=kind`, `CNI_PROVIDER=cilium` and `AGENTS=2`.

**What labctl stages:**
- Two containers beside the cluster, on the nodes' Docker network: an FRR router
  that learns routes over BGP only, and a partner API that lets in one address
- Namespace `edge-shop`: `checkout`, which the partner refuses, and `catalog`, a
  LoadBalancer Service without an address
- The ConfigMap `network-brief` with every address and AS number you need

**What you do:** send checkout's traffic to the partner out through one labelled
node with a `CiliumEgressGatewayPolicy`, give catalog an address from the
assigned pool, open a BGP session to the router and announce the address, and
keep the caller's own address with `externalTrafficPolicy: Local`.

**Checks (6):** Cilium and the shop are ready · the partner lets checkout in from
the allowed address while it runs on another node, and still refuses catalog ·
catalog has an address from the pool · the router has a BGP route to it, through
the nodes that run catalog and no others · a request from the router reaches
catalog with the router's own address.

`labctl scenario down` removes the two containers, the node label and the Cilium
objects labelled `app.kubernetes.io/part-of=cluster-edge-routing`.

---

### Share Services Between Two Clusters (`service-across-clusters`)

**Category:** networking · **Network plugin:** Cilium

Needs `PROFILE=kind` and `CNI_PROVIDER=cilium`. The second cluster takes about
1.5 GB of its own.

**What labctl stages:** a second kind cluster, `<your cluster>-west`, with its
own Cilium, pod range and cluster ID, and namespace `mesh-shop` in both. Here
`stock` is a Service without a pod and `catalog` runs; the west cluster runs
both. The west cluster's kubeconfig is in the lab's state directory.

**What you do:** connect your Cilium release to the west one, share `stock` so
that its name here reaches the pod there, share `catalog`, and keep its traffic
local until the local pod is gone.

**Checks (4):** Cilium is ready · each cluster's agents report the other one as
ready · stock answers here from the west cluster's pod · catalog answers only from
home, with the west pod standing by as a backend.

`labctl scenario down` deletes the west cluster and disconnects yours.

---

### Trace a Dropped Packet (`trace-dropped-packets`)

**Category:** networking · **Runtime:** kind with its own network plugin

Needs `PROFILE=kind` and `AGENTS=2`.

**What labctl stages:** namespace `trace-lab` with a ledger pod and a till that
calls it on each worker, and an agent on every node, installed by another team.
Half of one till's calls time out, while every pod is Ready and no NetworkPolicy
exists.

**What you do:** call the pods by address to find the one direction that fails,
capture the packet on both nodes with `kubectl debug`, find the firewall rule by
its counter and the agent that keeps writing it, and correct the agent's
configuration.

**Checks (3):** both ledgers are ready · every till reaches every ledger, on new
connections · an address outside the pod network is still refused, so removing
the agent or its rule does not pass.

`labctl scenario down` stops the agent and takes its chain off the nodes.

---

### Slow Network or Slow Code? Read It in Prometheus (`network-latency-metrics`)

**Category:** networking · **Network plugin:** Cilium

Needs `PROFILE=kind`, `CNI_PROVIDER=cilium` and `AGENTS=2`. The node's kernel has
to have `tc netem`, which Docker Desktop, Colima and most Linux distributions do.

**What labctl stages:**
- Namespace `lat-shop`: `checkout`, which calls `pricing` (slow code), `stock`
  (behind a link with 80 ms of extra delay) and `coupons` (a policy with the wrong
  port). CoreDNS is restarted on the other nodes if it runs on the slow one, so
  that only stock's path is slow.
- Hubble's metrics in Prometheus, and the dashboard
  `http://grafana.snowops.localhost/d/network-latency-metrics`

**What you do:** make Cilium time each request at the client and at the server,
see which wait belongs to the network, read who is dropped and why, write an
alert for each, watch both fire, then move stock off the slow node and correct
the port.

**Checks (7):** Cilium is ready · stock's requests are measured at both ends ·
`NetworkPathSlow` fired for stock and not for pricing · `NetworkDrops` fired for
coupons · stock answers fast from another node, with the link still slow ·
checkout reaches coupons and nobody else does · both alerts have cleared.

`labctl scenario down` takes the delay off the link and uncordons the workers.

---

### Route LLM Requests by Model Load (`llm-inference-routing`)

**Category:** networking · **Mesh:** Istio

The model servers are vLLM simulators: they queue, cache prompts and report the
metrics of the real one, and need no GPU.

**What labctl stages:** the Gateway API and InferencePool definitions, and
namespace `llm-lab` with three model servers behind a Service, a support chat
that asks them in turn, a batch job that keeps one server's queue full, and an
endpoint picker waiting for its pool.

**What you do:** read the queues, make the servers an `InferencePool`, route a
Gateway to it, move the support chat over, and see what happens while the picker
is away.

**Prerequisites:**
- Platform: mesh/istio

**Checks (6):** Istio and the three servers are ready · the gateway answers a chat
request · twelve new chats all avoid the busy server and use more than one other ·
chats that start with the same long prompt stay on one server · the support
chat's last ten answers were quick.

The busy server must still be busy for the grading to count, so stopping the
batch job does not pass. `labctl scenario down` removes the definitions it
installed, unless another Gateway uses them.

---

### Teach Cluster DNS New Names (`cluster-dns-routing`)

**Category:** networking · **Runtime:** kind, whose CoreDNS configuration is a
ConfigMap you own (`PROFILE=kind`)

**What labctl stages:** namespace `dns-lab` with a DNS server that owns
`corp.internal`, the `orders` service, `billing`, which looks up a company name
and calls orders by its old one, and `exporter`, which looks up outside names all
day. The original CoreDNS configuration is kept in the namespace.

**What you do:** add a server block to CoreDNS that forwards `corp.internal`,
rewrite `orders.shop.legacy` to the Service it became, and lower `ndots` for the
exporter.

**Checks (4):** every CoreDNS pod still answers for the cluster's own names ·
every one of them forwards the company zone, proven with a name made up for the
check that the company's server must see · the old name reaches orders, and no
other name under it does · the exporter's resolver has `ndots` 2 or less and
still finds Services by short name.

`labctl scenario down` puts the original configuration back and restarts CoreDNS.

---

### Give Pods a Second Network (`second-pod-network`)

**Category:** networking · **Runtime:** kind with its own network plugin

Needs `PROFILE=kind` and `AGENTS=2`. It stops on a cluster built with Cilium,
which removes other plugins' configuration from the nodes.

**What labctl stages:** Multus and the macvlan plugin on every node, a store that
listens on `10.50.0.10` only, a backup client on another node, and the
ConfigMap `network-brief` in namespace `storage-lab`.

**What you do:** define the storage network as a NetworkAttachmentDefinition and
attach both pods to it with the addresses from the brief.

**Checks (4):** Multus runs on every node · both pods have their address on a
second interface · the store answers the client from another node and sees its
storage address · the default route and cluster DNS still use the pod network.

---

### Decide Who May Call Whom in the Mesh (`mesh-service-identity`)

**Category:** networking · **Mesh:** Istio

**What labctl stages:** namespace `id-shop` with `payments` and three callers that
have a sidecar (`checkout`, `reports`, `cron`), and `scanner` in `id-outside`,
which has none. All four can call payments.

**What you do:** require mutual TLS, refuse every request with an
AuthorizationPolicy that allows nothing, then allow `checkout` to `POST /charge`
and `reports` to `GET /report`, each by its ServiceAccount.

**Prerequisites:**
- Platform: mesh/istio

**Checks (5):** Istio and payments are ready · scanner's plain-text connection is
closed while checkout's is answered · checkout can charge and do nothing else,
and nobody else can charge · reports can read its report and nothing else.

---

### Ask the Sidecar: Access Logs in the Mesh (`mesh-access-logs`)

**Category:** networking

**What labctl stages:**
- Namespace `log-shop`, in the mesh: `storefront` and the four services it calls
- Routes for them, three of which have a mistake, and mutual TLS required

**What you do:** turn on the access log of one sidecar for failed requests only,
with a `Telemetry` resource, read the response flag behind each 5xx (UH, UT, UC),
and fix the empty route, the short timeout and the TLS mode at their cause.

**Checks (5):** Istio is ready · a failed request is in the sidecar's log and a
good one is not · search answers · a one-second report succeeds and one that hangs
is still cut off · invoices answers over mutual TLS and refuses plain text.

`labctl scenario down` leaves Istio in place, because other scenarios use it.

---

### Follow One Slow Order Through Six Services (`trace-slow-hop`)

**Category:** networking

**What labctl stages:**
- Namespace `trace-shop`, in the mesh: `checkout`, `cart`, `pricing`, `tax`,
  `rates` and `shipping`, and a customer outside the mesh who orders once a second
- A route to `rates` with a delay somebody left in it
- Jaeger, with its page on the lab's ingress, and its name in Istio's mesh
  configuration

**What you do:** turn tracing on with a `Telemetry` resource, open one order in
Jaeger and see it blame `pricing`. The trace ends there because `pricing` does
not hand on the trace headers. Repair that, find the call where the caller waits
1.2 seconds for an answer that takes milliseconds, read the flag on its span, and
take the delay out of the route.

**Prerequisites:**
- Platform: ingress, mesh/istio

**Checks (5):** Istio and Jaeger are ready · five orders leave five traces · one
order is one trace through all six services · an order takes under a second, and
all six services still take part.

`labctl scenario down` takes the provider out of the mesh configuration and
leaves Istio in place, because other scenarios use it.

---

### Event-Driven Architecture (`event-driven-arch`)

**Category:** data

**The exercise:** a producer/consumer flow through Kafka is already running, and
producers have been ramped to five times what the consumer group can process, so
orders are piling up. Diagnose the backlog, then restore throughput by scaling
the group to the topic's partition count, and no further.

**What it stages:**
- An `orders` KafkaTopic (3 partitions) on the Strimzi `lab-kafka` cluster
- A producer and a consumer group (`order-processors`) built from the Apache
  Kafka console tools. The consumer sleeps 50ms per message, standing in for the
  work a real order processor does; that cost is what bounds one consumer to
  ~18 orders/second
- Stage 2: three producers at 5× rate (~29 orders/second), so lag climbs at
  roughly 11/s and a single consumer can never recover
- PodMonitors for both Kafka metric sources, and two Grafana dashboards

**What the learner does:** read the per-partition backlog from
`kafka-consumer-groups.sh` and the lag dashboard, then
`kubectl scale deployment/orders-consumer --replicas=3` and watch it drain. The
producers stay ramped throughout - stopping them is graded as not a fix.

**Prerequisites:**
- Platform: data/kafka, monitoring/metrics, monitoring/grafana
- Apps: none. This scenario runs entirely against Kafka and does not touch the
  bound workload.

**Checks (9):** Kafka cluster ready, orders topic ready, producers still ramped,
broker metrics scraped, consumer-lag metrics scraped, consumer group at full
width (three members, sustained), consumers within the partition ceiling,
backlog was observed, backlog drained.

Three of those carry the lesson. `consumer-group-at-full-width` reads Kafka's own
`kafka_consumergroup_members` rather than pod count, because a consumer pod can
be Ready and still not be in the group; it uses `min_over_time` so the members a
previous run leaves behind during termination cannot satisfy it.
`consumers-within-partition-ceiling` fails a learner who scales past three - a
partition is served by exactly one consumer in a group, so the extras sit idle
and add rebalance churn. And `backlog-was-observed` gates `backlog-drained`,
which is otherwise green at t=0 when nothing has piled up yet.

**Traps this scenario encodes:**
- A consumer that only prints its input absorbs any load the lab can generate,
  and the lag exercise becomes unperformable. The per-message cost is load-bearing.
- A consumer group outlives both the Deployments that joined it and the topic it
  read. Left behind, the next activation reports *negative* lag for several
  scrapes - committed offsets from the old topic ahead of the new one's log end.
  `scripts/reset-consumer-group.sh` deletes the group on activation and teardown,
  and the drained check clamps at zero as a second line of defence.
- Over-scaling puts the group into continuous rebalance, and
  `kafka-consumer-groups.sh --describe` then prints an empty table. That reads as
  "the group vanished"; it has not.

**Explore after activation:**
- Diagnose: `kubectl -n kafka exec lab-kafka-dual-role-0 -- bin/kafka-consumer-groups.sh --bootstrap-server localhost:9092 --describe --group order-processors`
- Drain it: `kubectl -n kafka scale deployment/orders-consumer --replicas=3` (or add a KEDA Kafka-lag `ScaledObject` with `maxReplicaCount: 3`)

---

### Secrets Management & Rotation (`secrets-management`)

**Category:** security

**What it deploys:**
- An ExternalSecret `<app>-secret` in the app's namespace that syncs Vault
  `secret/<app>` into the Secret `<app>-secrets`
- Two workloads consuming that Secret:
  `secret-consumer` mounts it as a **file** (`/etc/api/api-key`), `env-consumer`
  takes it as an **env var**: the control group
- A baseline value seeded at Vault `secret/<app>`
- A **Secret Rotation** Grafana dashboard (ESO sync calls, readiness, Vault API rate)

The `secrets/external-secrets` platform component installs the operator and the
`vault-backend` ClusterSecretStore, and names no app. The ExternalSecret is the
scenario's own, so it can be activated for any app on the same platform install,
and `scenario down` removes the ExternalSecret and the Secret it wrote while the
store stays.

**Prerequisites:**
- Platform: secrets/vault, secrets/external-secrets, monitoring/metrics
- Apps: the bound workload (go-api by default)

**Checks (9):** ESO controller ready, ExternalSecret ready, **ESO reports synced**
(promql on ESO's own Ready condition, no series means Prometheus is not scraping
ESO, a series pinned at 0 means ESO is telling you it cannot sync), both consumers
running, then four pending drill steps: **rotation performed** (the value in Vault
moved off the baseline), **rotation reached pod** (the file in the running
container equals Vault), **no redeploy needed**, **env consumer did not see it**
(the env-var pod is still on the old value, which is the lesson).

`no-redeploy-needed` is graded against a **checkpoint** the activation records,
the UID of the consumer pod and the Deployment's generation at the moment the
drill began, so passing means *this* pod, the one that was already running,
picked up a value it was never started with. Grading a literal
`observedGeneration == 1` instead would pass a pod that had been deleted and
recreated, since deleting a pod does not bump the Deployment's generation.

**Run the drill:**
- Watch the pod read the file: `kubectl -n <workload-ns> logs -l app=secret-consumer -f`
- Rotate in Vault: `kubectl -n vault exec vault-0 -- sh -c 'VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault kv put secret/go-api api-key=rotated-v2'`
- Watch the new value appear in the log with no restart (~90s), then compare:
  `kubectl -n <workload-ns> exec deploy/secret-consumer -- cat /etc/api/api-key` against
  `kubectl -n <workload-ns> exec deploy/env-consumer -- sh -c 'echo $API_KEY'`
- Grade it: `labctl scenario verify secrets-management`

> **Two hops, not one:** ESO refreshes the Secret every 15s, then the kubelet
> refreshes the mounted file on its own cycle - end to end is up to ~90s, so a
> PENDING `rotation-reached-pod` for a minute is normal.

> **Env vars are the trap:** the kubelet cannot rewrite a running process's
> environment, so `env-consumer` stays on its start-time value until something
> rolls it. Mount a secret as a file when you want rotation to be free. (The key is
> bound with `secretKeyRef`, not `envFrom`: `api-key` is not a valid env var name
> and `envFrom` would skip it silently.)

> **ESO backs off, and re-seeding alone will not wake it:** dev-mode Vault keeps
> its KV in memory, so a `vault-0` restart empties it and every ESO read fails.
> The failures back the controller off exponentially (within a few hours it is
> retrying hours apart, not on its 15s `refreshInterval`), so putting the value
> back changes nothing until a reconcile is due. Break the backoff with ESO's own
> idiom, which activation now does for you:
> `kubectl -n <workload-ns> annotate externalsecret <workload>-secret force-sync=$(date +%s) --overwrite`

> **Reading ESO's metrics:** the `namespace` label on `externalsecret_*` is the
> *controller's* namespace (`external-secrets`); Prometheus moved the real one to
> `exported_namespace`. Select on `name`, or on `exported_namespace`, never on
> `namespace`. And a *successful* rotation looks like nothing on these metrics:
> ESO reconciles every 15s whether the value moved or not, so the dashboard is
> there for the failure shape. The last hop into the container's file is not
> instrumented at all; watch that in the consumer's logs.

> **No secrets in git:** the Vault dev token comes from `VAULT_DEV_ROOT_TOKEN` (default `root`).

---

### Supply Chain Security (`supply-chain-security`)

**Category:** security

**What labctl stages:**
- A lab OCI registry (`registry:2.8.3`) in namespace `supply-chain`, with a
  ServiceAccount cosign runs as and read access for Kyverno to the signing key.
  The lab side-loads app images into the nodes and has no registry of its own,
  and a cosign signature is an OCI artifact that lives next to the image.
- The bound app's image, streamed from the local Docker daemon into the registry
  twice: as the build you sign, and in another manifest format as an unsigned
  copy with a different digest. The references are in the ConfigMap
  `supply-chain/supply-chain-images` (`candidate`, `candidate-in-cluster`,
  `unsigned`, `original`).
- Kyverno 3.9.0 (via Helm, on the platform values plus a forwarder in the
  admission controller pod; no policy installed)

The registry has two names. cosign and Trivy reach it as
`registry.supply-chain.svc.cluster.local:5000`; the kubelet pulls through
containerd on the node, which cannot resolve cluster DNS and speaks plain HTTP
only to `localhost`, so pods reference it as `localhost:30500` (a NodePort).
Kyverno's admission controller gets a forwarder on `localhost:30500` too, so it
reads each signature from the image's own repository and the policy needs no
`repository` override.

**What you do:**
1. Scan the build with a Trivy Job (`aquasec/trivy:0.58.1`) and read the HIGH
   and CRITICAL findings in its log. A one-shot Job is used rather than
   trivy-operator, which runs all the time and scans every workload in the
   cluster; the Job needs memory only while it runs.
2. Generate a cosign key pair inside the cluster
   (`generate-key-pair k8s://supply-chain/cosign-keys`) and sign the build by
   digest with `--tlog-upload=false`: no account, nothing leaves the lab.
3. Apply a `verifyImages` ClusterPolicy for the app's namespace in Audit and
   read the policy report.
4. Move the app onto the signed digest with `kubectl set image`, then promote the
   rule to Enforce.
5. Prove it with `kubectl create --dry-run=server`: the unsigned copy is refused
   and the signed build is admitted.

**Prerequisites:**
- Apps: the bound workload. Its image must be in the local Docker daemon
  (`labctl app build <app>`).

**Checks (7):** registry ready · images staged · Kyverno ready, then four
pending drill steps: **image scanned** (the Trivy Job succeeded) · **policy
enforcing** (a `verifyImages` rule whose failure action is Enforce, that matches
the app's namespace and does not exclude it or override it to Audit) ·
**unsigned image rejected** (a server-side dry-run create of a pod with the
unsigned copy, and one with the app's original image, are both denied by the
Kyverno webhook) · **signed image runs** (the build has a cosign signature in the
registry, the Deployment runs it by digest, a pod with it is Running and ready,
and a dry-run pod with it is admitted).

A policy in Audit, one that excludes the namespace, one that matches another
namespace, or one whose `imageReferences` cover only the lab registry fails at
least one of the last three. So does signing the unsigned copy. A probe that
fails for any reason other than a Kyverno denial, such as an unreachable API
server, fails the check.

**Footprint:** the registry requests 32 MiB; the Trivy Job asks for 256 MiB
(limit 1 GiB) while it runs, and needs internet access to download its
vulnerability database. Measured on a k3d lab, the registry uses about 10 MiB
and the scan, key and signing pods add about 50 MiB while they run, so
`requirements.memory` is 100Mi; Kyverno's own pods use about 340 MiB.

**Teardown:** `scenario down` deletes the `verify-signed-images` policy, puts the
app back on the image it ran before activation, and removes the registry with
its namespace.

---

### Day-2 Drill: Node Drain Under Load (`node-drain-drill`)

**Category:** operations

**What labctl stages:**
- The shape the drill needs: the workload scaled to 3 replicas, and the nodes
  currently holding its pods recorded so the drain can be graded
- A **Node Drain Drill** Grafana dashboard (`/d/node-drain-drill`): success rate,
  cordoned nodes, pod placement per node, ready vs desired replicas

**What you do:** write and apply the `PodDisruptionBudget`, start traffic, then
cordon and drain a worker node with `kubectl` and put it back. Nothing performs
the drain for you - draining is the transferable skill.

**Prerequisites:**
- Platform: ingress, monitoring/metrics
- Apps: the bound workload
- Two agent nodes. The default lab has one; on k3d, `scenario up` adds the
  second for the run and `scenario down` removes it. kind cannot add nodes to a
  running cluster: set `AGENTS=2` in `.env` and `labctl reset --rebuild` first.

**Checks (8):** workload ≥2 ready (guard) · PDB present · exactly one PDB selects
the workload · PDB tracks ≥2 healthy pods · traffic is flowing · a node that held
the workload now holds none · **success rate ≥ 99.5%** across the drain (promql) ·
no node left cordoned.

**Run the drill:**
- Apply your PDB: `labctl scenario render node-drain-drill manifests/baseline.yaml --app <app> | kubectl apply -f -`
- Start traffic: `labctl traffic start --profile steady --rps 20`
- See placement, then `kubectl cordon <node>` and
  `kubectl drain <node> --ignore-daemonsets --delete-emptydir-data`
- `kubectl uncordon <node>` and grade: `labctl scenario verify node-drain-drill`

> **Two traps this drill will walk you into, on purpose.**
> *Only one PDB may cover a pod.* The eviction API refuses a pod matched by two,
> and `kubectl drain` then fails partway through with an error naming neither -
> `chaos-engineering` and `cluster-upgrade-drill` both ship a budget for the same
> workload, so leaving one active collides. A check catches it before you drain.
> *Node-local storage does not move.* Prometheus, Loki and Alertmanager use
> `local-path` volumes, and a local PV is pinned to its node by node affinity, so
> draining that node leaves them `Pending` until you uncordon. That is why the
> drain is graded from cluster state rather than from a metric: the node you
> drain may be the one running the observer.

---

### Day-2 Drill: Rolling Cluster Upgrade Under Load (`cluster-upgrade-drill`)

**Category:** operations

**What it deploys:**
- The shape the drill needs: go-api scaled to 3 replicas. The
  `PodDisruptionBudget` is yours to write and apply: that is objective one
- A **Cluster Upgrade Drill** Grafana dashboard (`/d/cluster-upgrade-drill`)
  plotting nodes by kubelet version, go-api pods per node, cordoned nodes, the
  PDB's healthy-pods vs disruptions-allowed, and the success rate being graded

**Prerequisites:**
- Platform: ingress, monitoring/metrics
- Apps: go-api
- Runtime: k3d only, with two agent nodes. On the default lab (one agent),
  `scenario up` adds the second for the run; the drill replaces an agent as it
  upgrades, so the lab ends with one agent under a new name.

**Checks (8):** PDB present, PDB protects >=2 healthy, workload >=2 ready, all nodes
Ready and uncordoned (script), no node left behind on the old version (script),
workload survived the roll and is still spread across nodes (script), traffic was
actually flowing (promql), **success rate >= 99%** across the upgrade window
(promql).

**Run the drill:**
- Start traffic: `labctl traffic start --profile steady --rps 20`
- Apply your PDB: `labctl scenario render cluster-upgrade-drill manifests/baseline.yaml --app <app> | kubectl apply -f -`
- Per worker node, cordon and drain it yourself:
  `kubectl cordon <node>` then
  `kubectl drain <node> --ignore-daemonsets --delete-emptydir-data --timeout=120s`
- Then replace the drained node:
  `TARGET_K3S_VERSION=<tag> bash scenarios/cluster-upgrade-drill/scripts/roll-node.sh <node>`
- Grade it: `labctl scenario verify cluster-upgrade-drill`

> **Honest scope:** k3d has no in-place node upgrade. `roll-node.sh` replaces one
> already-drained agent node with a fresh one on the target k3s image - a faithful
> rolling **worker** upgrade, and the same operation a managed node group performs.
> It refuses to touch a node you have not drained, refuses a downgrade, and refuses
> a kubelet more than three minor versions behind the API server. The control-plane
> node is left as-is; managed clusters upgrade it first.

> **Node replacement destroys local storage.** Any local-path PersistentVolume
> pinned to a node you replace is lost and its claim sits Pending forever - in
> this lab that routinely strands Prometheus itself, so the drill can no longer
> be graded. `roll-node.sh` warns before deleting such a node, and
> `scripts/reclaim-stranded-pvcs.sh` (try `DRY_RUN=true` first) releases the dead
> claims so their StatefulSets rebind. A drain also evicts the k6 traffic Job,
> which does not restart itself - check `labctl traffic status` after each roll.
> See [R04 §8](runbooks/R04-lab-lifecycle.md) for the full set of node-replacement
> traps.


> **Rolling a node used to break the cluster's load balancer - permanently.**
> k3d's `serverlb` holds its nginx upstreams as a fixed list of node names
> captured at cluster creation. `roll-node.sh` replaces a node under a *new* name
> (`agent-0` → `agent-0-0` → `agent-0-0-0`) and nothing updated that list. It is
> invisible while the cluster keeps running, because nginx is already up, but on
> the next restart confd re-renders the config, nginx fails validation on the
> missing host (`[emerg] host not found in upstream "k3d-snowops-agent-0:443"`)
> and the load balancer never starts. One dead upstream takes down the whole
> listener set **including the 6443 mapping the kubeconfig points at**, so the
> entire lab, API server included, is unreachable. Observed for real on
> 2026-09-09 after a Docker restart. k3d updates the list for servers only, so
> any deleted agent stays in it. `roll-node.sh` and `remove-agents.sh` now
> replace every name of a missing container with the live nodes of the same
> role and restart the load balancer, and `labctl start` does the same for a lab
> already in that state instead of stopping at "API server is not answering"
> (seen again on 2026-10-21). See [R04 §8](runbooks/R04-lab-lifecycle.md).



**Checks (8).** Four are the drill and stay PENDING until it is done:
`no-node-left-behind`, `workload-survived-the-roll`, `traffic-is-flowing` and
`availability-held-during-upgrade`.

> **A cluster nobody touched passes every version test there is.** One distinct
> kubelet version across every node is what "finished" and "never started" both
> look like, so `no-node-left-behind` used to be green before the drill began.
> Activation now records the workers **by UID** and the check refuses to call the
> roll finished while any of them is still the same node. UID, not name: k3d
> reuses a node's name whenever it can, so a genuinely rolled worker usually
> comes back called exactly what it was.
>
> The check grades the workers only. The drill never rolls the control plane, so
> it keeps the version it started on: workers on `v1.33.13` next to a `v1.33.6`
> server is a finished roll. Workers left on different versions fail it.

> **The availability grade was a ratio of two rates, which reads 1.00 on an idle
> cluster.** The scenario's headline number was therefore green on an untouched
> lab - sitting next to a `traffic-is-flowing` check correctly reporting there
> was nothing to measure. It is now a script that requires a roll to have
> started, requires real load, and measures from the roll rather than a fixed ten
> minutes back. It also clamps the window to what Prometheus can actually see,
> because this drill can destroy Prometheus's own volume.

> **`roll-node.sh` failed whenever k3d reused the node name.** It identified the
> replacement by diffing node *names* before and after, so when the name came
> back unchanged the diff was empty and it died with "the replacement node did
> not register with the API server" - about a node that had registered perfectly.
> It now diffs UIDs, polls for registration instead of reading once, and no
> longer swallows the `k3d node create` error behind `|| true`.

> **The stranded-PVC recovery did not recover the common case.** It looked for
> volumes pinned to a node that no longer exists. When the name is reused the
> affinity still matches, the pod schedules happily and then cannot mount -
> `MountVolume.NewMounter initialization failed ... path ... does not exist`: 
> and the script reported "No stranded volumes" while three pods sat stuck for
> ever. It now also detects that case from the kubelet's own FailedMount events.
> Verified live: it found and released Prometheus, Alertmanager and Loki after a
> real roll.

> **Rolling the node that holds your observability stack is part of the lesson.**
> Prometheus, Loki and Alertmanager use `local-path` volumes pinned to a node; if
> that node is the one you roll, their data goes with it. Run
> `reclaim-stranded-pvcs.sh` (with `DRY_RUN=true` first), and expect the metrics
> history, not the lab, to be gone.

> **A drain will block on someone else's PodDisruptionBudget.** Confirmed live:
> the drain stalled for the full five-minute timeout on single-replica `istiod`,
> whose PDB forbids evicting its last pod. `kubectl get pdb -A -o wide` and look
> for ALLOWED DISRUPTIONS 0. This is the drain working correctly and the most
> common reason a real node roll stalls.

---

### Day-2 Drill: Namespace Backup & Restore (`backup-restore-drill`)

**Category:** operations

**What it deploys:**
- A `restore-marker` ConfigMap in the workload namespace carrying a **token
  minted at activation**. The token lives in exactly two places, the cluster and
  your archive, which is what makes a restore distinguishable from a re-create
- A `data-writer` Deployment mounting a PVC (`restore-data`) that persists a
  random `boot-id` on its PersistentVolume, so PV-data loss is **measured**, not
  just described
- A Grafana dashboard (`/d/backup-restore`) plotting the object count through the
  loss and the restore, and the **age of the volume behind the claim**, which
  drops to zero the moment a restore provisions a replacement

**Prerequisites:**
- Apps: the bound workload
- `jq`, which does the scrubbing. `labctl doctor` lists it alongside the rest of
  the toolchain; it is optional there because the lab stands up without it

**Checks (8):** namespace exists, workload running, data-writer running, **backup
archive usable**, **loss was observed**, **restore round-tripped**, restore PVC
present, **PV data loss demonstrated**. The last five are `pending`: they render
as PENDING, not FAIL, until the matching drill step is done. Three of them grade
something live state alone cannot see:

- *usable*, not merely present: the archive is parsed, and must contain the
  restore marker with the current token. An empty file created by `touch` fails.
- *loss was observed*: nothing in a healthy namespace distinguishes "I restored
  it" from "I never broke it", so the loss has to be witnessed. Every verify that
  finds the marker missing records it; that run is the evidence.
- *round-tripped*: the live marker's token must equal the archive's.
  `labctl scenario up --force` mints a new token and turns this red, because
  re-staging is not a restore.

**Run the drill (real `kubectl` - the commands you would use on a live cluster):**
- Back up: `bash scenarios/backup-restore-drill/scripts/backup.sh <workload-ns>`
  (read it - it is `kubectl get … -o json | jq <scrub>`). It also records the
  data-writer's `boot-id`: the fingerprint of the data the archive does *not*
  contain.
- Simulate loss: `kubectl -n <workload-ns> delete configmap restore-marker`
- **Verify while it is lost**: that run is what grades the loss
- Restore: `kubectl apply --server-side --force-conflicts -f ~/.snowops/state/<cluster>/backups/<workload-ns>-latest.json`
- Then the hard half: `kubectl -n <workload-ns> delete deploy data-writer &&
  kubectl -n <workload-ns> delete pvc restore-data`, restore again, and run
  `observe-pv-data.sh`: the `boot-id` changed.

> **Manifest-level backup:** archives round-trip Kubernetes objects, not
> PersistentVolume data. Delete the ConfigMap and the `boot-id` survives a
> restore; delete the claim and it comes back bound to a brand-new empty volume.
> The object round-trips, the data does not. For stateful data use a volume
> snapshot, or Velero with a copy of the files: the
> [`disaster-recovery`](#lose-a-namespace-bring-back-its-data-disaster-recovery)
> scenario.

> **Restore is point-in-time.** It re-applies the captured object specs
> wholesale, so drift after the backup (a scale-up, a new image, a changed
> probe) is overwritten. When an HPA owns a Deployment's scaling, strip
> `spec.replicas` from that Deployment in the archive before restoring. Without
> that strip, the captured count competes with the HPA's.

> **Deleting the whole namespace** also works, `restore.sh` recreates it before
> applying, but the archive deliberately skips Helm release Secrets, so the
> workload comes back as loose objects with no release behind them. Finish with
> `labctl app deploy <workload>` to put it back under management.

> **Teardown removes the archives** along with the marker. They are keyed to a
> token that teardown destroys, so a kept archive would only grade red next time.

---

### Lose a Namespace, Bring Back Its Data (`disaster-recovery`)

**Category:** operations

**What labctl stages:**
- Namespace `recovery-shop`: a shop that writes every order to a volume, and a
  catalogue of 16 MiB beside them
- Namespace `recovery-customers`: customers who order once a second and keep each
  receipt on a volume of their own. They outlast the shop, so they can say what it
  had accepted
- A Grafana dashboard (`/d/disaster-recovery`) with the outage, the loss, and the
  backups that took the volume beside those that did not

**What you do:** take a backup, see it say Completed, and find out that it holds
no volume. Take one that does, let orders go on for a minute, and delete the
namespace. Restore it, then read the two numbers every recovery is judged by: how
many seconds of orders are gone (the recovery point), and how long customers were
refused (the recovery time).

**Prerequisites:**
- Platform: ingress, monitoring/metrics, monitoring/grafana, storage/seaweedfs,
  backup/velero

**Checks (7):** Velero reaches its bucket · the customers and their record are there · a backup
of this activation holds the whole volume · the shop there now was restored from
that backup · the catalogue has its checksum and every order from before the
backup has its receipt · the loss is within its target · the outage is within its
target.

The last five are `pending` until you have done the step. A restored namespace
with an empty volume fails, and so do a shop you made again and a backup older
than the activation. Set your own targets with `--set MaxLossMinutes=5` and
`--set MaxOutageMinutes=2`.

**Run the drill:** the ten commands under `labctl scenario info
disaster-recovery`. `bash scenarios/disaster-recovery/scripts/measure.sh` draws
the drill as the customers saw it and prints the numbers the checks grade:

```
####xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx......####
# kept  x lost  . no order taken  (2 s each)

Restored from the backup shop-1 at 2027-01-01T12:50:54Z
  orders placed before the restore 78
  of these in the restored shop    9
  lost                             69
  recovery point (RPO)             69 seconds, target 15 minutes
  recovery time (RTO)              14 seconds, target 10 minutes
```

> **The bucket is in the lab's own cluster.** That covers a deleted namespace. It
> does not cover a lost cluster: a real bucket is somewhere else, with other
> credentials.

> **A file copy is not a snapshot.** The node agent reads the files while the shop
> writes them. Orders are only ever appended, and the shop drops a line cut in
> half when it starts. A database needs a backup hook or a volume snapshot.

`labctl scenario down` removes both namespaces and the backups that name them,
with their data in the bucket. A backup of the whole cluster stays, and while it
holds copies of the shop's volume, so do the drill's own: they share a repository.
Velero and the store stay too, because other scenarios can use them.

---

### Cost & Capacity: Right-Sizing (`cost-right-sizing`)

**Category:** cost

**The exercise:** the bound workload arrives reserving up to 2000m CPU and 1Gi
of memory - many times what it uses. Drive real traffic, read the gap
between reserved and used, then right-size the requests.

**What it stages:**
- `inflate.sh`, which puts the workload into the over-provisioned state with one
  `kubectl set resources`: the exact inverse of the fix, and records the sizing
  the workload arrived with in an annotation so teardown can restore it. It
  mutates the running Deployment directly rather than via a Helm upgrade, so it
  works no matter how the workload was deployed. The request is three quarters
  of what the roomiest node has free, capped at 2000m CPU and 1Gi; when that is
  under 500m or 512Mi it stops at once and says what to free, instead of
  waiting on a pod that cannot schedule.
- A ServiceMonitor for OpenCost, so its cost figures reach Prometheus instead of
  living only inside its own UI
- A dashboard plotting requests against usage, CPU efficiency, OpenCost
  allocation and throttling

**Checks (8):** four guard the environment (workload running, OpenCost running,
cost metrics scraped, `/health` returns 200). Four grade the drill: the workload
is under real load, the CPU request is right-sized, the memory request is
right-sized, and the workload is not being throttled.

**Grading has two sides, and that is the point.** A request over the waste
ceiling fails, and so does one *under* the peak the workload actually reached.
An upper bound alone makes `--requests=cpu=1m` a full-marks answer to a scenario
about sizing requests correctly.

**Traps this scenario encodes:**
- **Sizing an idle workload is not right-sizing.** With no traffic the measured
  peak collapses to a couple of millicores and an absurd request clears the
  floor. `workload-under-load` is graded before the sizing checks for that reason.
- **The floor is a peak over a window, not a spot reading.** It comes from
  Prometheus, not `kubectl top`: a sample taken while the workload happened to be
  quiet blesses a request that throttles the moment traffic returns, and
  metrics-server is briefly blind to a pod that has just rolled - exactly when the
  learner re-runs verify after right-sizing.
- **Requests bill; limits throttle.** `workload-not-throttled` catches the learner
  who cuts both to the same small number, capping the workload below what it
  needs rather than saving anything.
- **Prometheus overwrites a target's exported labels.** OpenCost reports one
  series per container in the cluster, carrying that container's own namespace
  and pod labels. Without `honorLabels: true` every cost series comes back
  labelled `namespace="opencost"` and every per-namespace cost query returns
  nothing while the data is plainly there.
- **A dotted annotation key needs escaping in jsonpath.** `snowops.net/...` reads
  as nested fields unless the dots are escaped, so the restore read nothing and
  set the shared workload's requests and limits to zero on teardown.

**Prerequisites:**
- Platform: cost/opencost, monitoring/metrics, ingress
- Apps: the bound workload

> `cost/opencost` needs `monitoring/metrics` (Prometheus + kube-state-metrics) to
> compute allocation, without it the OpenCost API returns no cost data. `scenario
> up` warns if a platform prerequisite is missing and prints the `labctl platform
> up <component>` command to install it.

**The drill:**

1. `labctl scenario up cost-right-sizing`: inflates the requests; the two sizing
   checks report **pending**
2. `labctl traffic start --profile steady --rps 25`: without load the peak is
   meaningless and the floor cannot bite
3. Read the gap on `http://grafana.snowops.localhost/d/cost-right-sizing`, and the cost in
   the OpenCost UI at `http://opencost.snowops.localhost`
4. Right-size above the observed peak and under the ceiling:
   `kubectl -n <workload-ns> set resources deployment <workload> --requests=cpu=<peak+headroom>,memory=<peak+headroom>`
5. `labctl scenario verify cost-right-sizing`: all checks **pass**
6. `labctl scenario down cost-right-sizing` restores the sizing the workload
   arrived with; it is shared with every other scenario

> **k3d note:** no real billing API - OpenCost uses on-prem pricing defaults
> (~$0.048/CPU-hr). Cost numbers are relative; the before/after contrast is real.

---

Full YAML reference: [scenario schema](reference/scenario-schema.md).
Sharing scenarios from your own repository, and the security implications of
doing so, are covered there too.
