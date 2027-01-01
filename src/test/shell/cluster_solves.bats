#!/usr/bin/env bats
# SPDX-License-Identifier: Apache-2.0
#
# The scenarios' test/solve.sh scripts and the library they share. Each solve
# runs against a scratch project root that holds the real solve library and
# stand-ins for the item's own helper scripts, so a test asserts what the
# solve does: the commands it runs, in order, and where it gives up.

load 'helpers/stub'

setup() {
  stub_setup
  ROOT="$(project_root)"
  SCRATCH="$BATS_TEST_TMPDIR/root"
  mkdir -p "$SCRATCH/src/test/cluster"
  cp "$ROOT/src/test/cluster/solve-lib.sh" "$SCRATCH/src/test/cluster/"
  export WORKLOAD_NAME=go-api WORKLOAD_NAMESPACE=go-api PROJECT_ROOT="$SCRATCH"
  export LABCTL="$STUB_BIN/labctl" APPLIED="$BATS_TEST_TMPDIR/applied"
  # A large poll with sleep stubbed: a wait that never succeeds gives up after
  # a few polls instead of spinning.
  export SOLVE_POLL_SECONDS=100
  stub_script sleep <<'STUB'
exit 0
STUB
  # labctl renders a file as a marker naming it; verify fails unless told.
  stub_script labctl <<'STUB'
case "$*" in
  "scenario render "*) echo "rendered: $4" ;;
  "scenario verify "*) [ "${VERIFY_PASSES:-no}" = yes ] ;;
esac
STUB
}

teardown() { stub_teardown; }

# solve_copy <scenario> copies the solve into the scratch root, so it finds
# the scratch library and the stand-in scripts.
solve_copy() {
  mkdir -p "$SCRATCH/scenarios/$1/test" "$SCRATCH/scenarios/$1/scripts"
  cp "$ROOT/scenarios/$1/test/solve.sh" "$SCRATCH/scenarios/$1/test/solve.sh"
  SOLVE="$SCRATCH/scenarios/$1/test/solve.sh"
}

# fake_script <scenario> <script> stands in for one of the item's scripts and
# records its arguments, with any VAR it is told to report.
fake_script() {
  printf '#!/bin/sh\nprintf "%%s\\t%%s\\n" %s "$*" >>"$STUB_LOG"\n%s\n' "$2" "${3:-}" \
    >"$SCRATCH/scenarios/$1/scripts/$2"
  chmod +x "$SCRATCH/scenarios/$1/scripts/$2"
}

# kubectl_with records what `kubectl apply -f -` was fed, then runs the
# rest of the stub body given on stdin.
kubectl_with() {
  {
    printf 'case "$*" in "apply -f -") cat >>"$APPLIED"; exit 0 ;; esac\n'
    cat
  } | stub_script kubectl
}

# in_order <name> <substring>... fails unless the calls appear in that order.
in_order() {
  local name="$1" last=0 n
  shift
  for want in "$@"; do
    n=$(calls_for "$name" | tail -n "+$((last + 1))" | grep -n -F -- "$want" | head -1 | cut -d: -f1)
    [ -n "$n" ] || { echo "no $name call with '$want' after the previous step"; return 1; }
    last=$((last + n))
  done
}

# ── solve-lib ────────────────────────────────────────────────────────────────

@test "wait_until retries until the command succeeds" {
  export COUNT="$BATS_TEST_TMPDIR/count"
  echo 0 >"$COUNT"
  third_time() { n=$(($(cat "$COUNT") + 1)); echo "$n" >"$COUNT"; [ "$n" -ge 3 ]; }
  . "$SCRATCH/src/test/cluster/solve-lib.sh"
  SOLVE_POLL_SECONDS=1 wait_until 10 "the third try" third_time
  [ "$(cat "$COUNT")" -eq 3 ]
}

@test "wait_until gives up after its limit, naming what never happened" {
  . "$SCRATCH/src/test/cluster/solve-lib.sh"
  run wait_until 250 "the moon landing" false
  [ "$status" -ne 0 ]
  [[ "$output" == *"the moon landing did not happen within 250s"* ]] || false
}

@test "at_least compares the query's answer, and an empty answer is not enough" {
  stub_script curl <<'STUB'
[ -n "$PROM_VALUE" ] && printf '{"data":{"result":[{"value":[1,"%s"]}]}}' "$PROM_VALUE"
exit 0
STUB
  . "$SCRATCH/src/test/cluster/solve-lib.sh"
  PROM_VALUE=1500 at_least 'q' 1500
  PROM_VALUE=1499.5 run at_least 'q' 1500
  [ "$status" -ne 0 ]
  PROM_VALUE="" run at_least 'q' 0
  [ "$status" -ne 0 ]
}

# ── autoscaling-under-load ───────────────────────────────────────────────────

@test "autoscaling: applies the ScaledObject, drives the spike, waits for a scale-up" {
  solve_copy autoscaling-under-load
  export REPLICAS_FILE="$BATS_TEST_TMPDIR/replicas"
  echo 1 >"$REPLICAS_FILE"
  kubectl_with <<'STUB'
case "$*" in
  *currentReplicas*) cat "$REPLICAS_FILE"; echo 3 >"$REPLICAS_FILE" ;;
esac
exit 0
STUB
  run "$SOLVE"
  [ "$status" -eq 0 ]
  grep -q "rendered: manifests/scaledobject.yaml" "$APPLIED"
  assert_called labctl "traffic start --app go-api --profile spike --rps 10"
  [ "$(call_count kubectl currentReplicas)" -eq 2 ]
}

@test "autoscaling: fails when KEDA never scales the workload" {
  solve_copy autoscaling-under-load
  kubectl_with <<'STUB'
case "$*" in *currentReplicas*) echo 1 ;; esac
exit 0
STUB
  run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"go-api scaling above one replica did not happen"* ]] || false
}

# ── backup-restore-drill ─────────────────────────────────────────────────────

backup_root() {
  solve_copy backup-restore-drill
  cp "$ROOT/scenarios/backup-restore-drill/scripts/_backup_lib.sh" "$SCRATCH/scenarios/backup-restore-drill/scripts/"
  export BACKUP_DIR="$BATS_TEST_TMPDIR/backups"
  mkdir -p "$BACKUP_DIR"
  fake_script backup-restore-drill backup.sh 'echo "2026-10-14T10:00:00Z old-boot" >"$BACKUP_DIR/go-api-bootid.log"'
  fake_script backup-restore-drill restore.sh
}

@test "backup-restore: backs up, proves the loss, restores, then replaces the volume" {
  backup_root
  kubectl_with <<'STUB'
case "$*" in
  *"get pod"*) echo data-writer-1 ;;
  *"exec data-writer-1"*) echo new-boot ;;
esac
exit 0
STUB
  run "$SOLVE"
  [ "$status" -eq 0 ]
  assert_called backup.sh "go-api"
  assert_called labctl "scenario verify backup-restore-drill"
  in_order kubectl "delete configmap restore-marker" \
    "apply --server-side --force-conflicts -f $BACKUP_DIR/go-api-latest.json" \
    "delete deploy data-writer" "delete pvc restore-data"
  assert_called restore.sh "go-api"
}

@test "backup-restore: stops when verify passes with the marker deleted" {
  backup_root
  kubectl_with <<'STUB'
case "$*" in
  *"get pod"*) echo data-writer-1 ;;
  *"exec data-writer-1"*) echo old-boot ;;
esac
exit 0
STUB
  VERIFY_PASSES=yes run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"verify passed with the restore marker deleted"* ]] || false
  refute_called kubectl "apply --server-side"
}

@test "backup-restore: fails when the backup recorded no boot-id to compare against" {
  backup_root
  fake_script backup-restore-drill backup.sh
  kubectl_with <<'STUB'
case "$*" in
  *"get pod"*) echo data-writer-1 ;;
  *"exec data-writer-1"*) echo new-boot ;;
esac
exit 0
STUB
  run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"the backup recorded no boot-id"* ]] || false
  refute_called kubectl "delete pvc"
}

@test "backup-restore: waits for the data-writer before it backs up" {
  backup_root
  kubectl_with <<'STUB'
case "$*" in *"get pod"*) exit 0 ;; esac
exit 0
STUB
  run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"the data-writer serving a boot-id did not happen"* ]] || false
  refute_called backup.sh
}

@test "backup-restore: fails when the restored volume still holds the old data" {
  backup_root
  kubectl_with <<'STUB'
case "$*" in
  *"get pod"*) echo data-writer-1 ;;
  *"exec data-writer-1"*) echo old-boot ;;
esac
exit 0
STUB
  run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"a boot-id from a new volume did not happen"* ]] || false
}

# ── chaos-engineering ────────────────────────────────────────────────────────

@test "chaos: kills a pod, hardens to three replicas, verifies, and re-runs the experiment" {
  solve_copy chaos-engineering
  fake_script chaos-engineering inject.sh
  kubectl_with <<'STUB'
exit 0
STUB
  run "$SOLVE"
  [ "$status" -eq 0 ]
  assert_called labctl "traffic start --app go-api --profile browse --rps 20"
  [ "$(call_count inject.sh "pod-kill --app go-api --namespace go-api")" -eq 2 ]
  in_order kubectl "-n go-api scale deploy/go-api --replicas=3" "rollout status deploy/go-api" \
    "delete podchaos pod-kill-go-api -n go-api"
  in_order labctl "traffic start" "scenario verify chaos-engineering"
}

@test "chaos: stops when verify passes before the hardened service is re-tested" {
  solve_copy chaos-engineering
  fake_script chaos-engineering inject.sh
  kubectl_with <<'STUB'
exit 0
STUB
  VERIFY_PASSES=yes run "$SOLVE"
  [ "$status" -ne 0 ]
  [ "$(call_count inject.sh pod-kill)" -eq 1 ]
}

# ── cluster-upgrade-drill ────────────────────────────────────────────────────

@test "cluster-upgrade: rolls every worker onto the control plane's version, one at a time" {
  solve_copy cluster-upgrade-drill
  fake_script cluster-upgrade-drill roll-node.sh 'echo "target=$TARGET_K3S_VERSION" >>"$STUB_LOG"'
  fake_script cluster-upgrade-drill reclaim-stranded-pvcs.sh
  kubectl_with <<'STUB'
case "$*" in
  "get node -l node-role"*) echo "v1.33.6+k3s1" ;;
  "get nodes -l !node-role"*) echo "agent-0 agent-1" ;;
esac
exit 0
STUB
  run "$SOLVE"
  [ "$status" -eq 0 ]
  grep -q "rendered: manifests/baseline.yaml" "$APPLIED"
  in_order kubectl "cordon agent-0" "drain agent-0 --ignore-daemonsets" "cordon agent-1" "drain agent-1"
  [ "$(grep -c 'target=v1.33.6-k3s1' "$STUB_LOG")" -eq 2 ]
  assert_called roll-node.sh "agent-1"
  assert_called reclaim-stranded-pvcs.sh
  [ "$(call_count labctl "traffic start")" -eq 2 ]
}

@test "cluster-upgrade: fails when there is no worker to roll" {
  solve_copy cluster-upgrade-drill
  fake_script cluster-upgrade-drill roll-node.sh
  kubectl_with <<'STUB'
case "$*" in "get node -l node-role"*) echo "v1.33.6+k3s1" ;; esac
exit 0
STUB
  run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"no worker nodes to roll"* ]] || false
  refute_called kubectl drain
}

# ── event-driven-arch ────────────────────────────────────────────────────────

@test "event-driven: waits for the backlog, then scales consumers to the partition count" {
  solve_copy event-driven-arch
  stub_script curl <<'STUB'
printf '{"data":{"result":[{"value":[1,"1800"]}]}}'
STUB
  kubectl_with <<'STUB'
case "$*" in *"kafkatopic orders"*) echo 3 ;; esac
exit 0
STUB
  run "$SOLVE"
  [ "$status" -eq 0 ]
  assert_called curl "kafka_consumergroup_lag"
  assert_called kubectl "-n kafka scale deployment/orders-consumer --replicas=3"
}

@test "event-driven: does not scale before a backlog was seen" {
  solve_copy event-driven-arch
  stub_script curl <<'STUB'
printf '{"data":{"result":[{"value":[1,"200"]}]}}'
STUB
  kubectl_with <<'STUB'
exit 0
STUB
  run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"a backlog of 1500 orders did not happen"* ]] || false
  refute_called kubectl scale
}

# ── gateway-api-migration ────────────────────────────────────────────────────

gateway_kubectl() {
  kubectl_with <<'STUB'
case "$*" in
  *"get svc"*) echo 10.0.0.9 ;;
  *"get httproute"*) printf '%s\n' "${ROUTE_STATES-True}" ;;
esac
exit 0
STUB
}

# prom_answers makes every Prometheus query answer $PROM_VALUE, or nothing.
prom_answers() {
  stub_script curl <<'STUB'
[ -n "$PROM_VALUE" ] && printf '{"data":{"result":[{"value":[1,"%s"]}]}}' "$PROM_VALUE"
exit 0
STUB
}

@test "gateway-api: builds the Gateway, TLS, split and grant, moves the client, then deletes the Ingress" {
  solve_copy gateway-api-migration
  gateway_kubectl
  prom_answers
  PROM_VALUE=5 run "$SOLVE"
  [ "$status" -eq 0 ]
  [ "$(grep -c '^rendered: ' "$APPLIED")" -eq 6 ]
  [ "$(sed -n 1p "$APPLIED")" = "rendered: manifests/gateway.yaml" ]
  grep -q "rendered: manifests/canary-route.yaml" "$APPLIED"
  [ "$(tail -1 "$APPLIED")" = "rendered: manifests/reference-grant.yaml" ]
  in_order kubectl "wait gateway/shop" "wait certificate/shop-tls" "wait gateway/shop" \
    "set env deployment/shop-edge-client EDGE=gateway GATEWAY_ADDR=10.0.0.9" \
    "delete ingress shop"
}

@test "gateway-api: deletes the Ingress only after the client's requests reach the Gateway" {
  solve_copy gateway-api-migration
  gateway_kubectl
  prom_answers
  PROM_VALUE=5 run "$SOLVE"
  [ "$status" -eq 0 ]
  query=$(grep -n 'edge="gateway"' "$STUB_LOG" | tail -1 | cut -d: -f1)
  delete=$(grep -n 'delete ingress shop' "$STUB_LOG" | cut -d: -f1)
  [ -n "$query" ] && [ "$query" -lt "$delete" ]
}

@test "gateway-api: keeps the Ingress when no request ever reaches the Gateway" {
  solve_copy gateway-api-migration
  gateway_kubectl
  prom_answers
  PROM_VALUE="" run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"the client sending to the Gateway did not happen"* ]] || false
  refute_called kubectl "delete ingress"
}

@test "gateway-api: does not move the client while a route reference is refused" {
  solve_copy gateway-api-migration
  gateway_kubectl
  prom_answers
  ROUTE_STATES=False PROM_VALUE=5 run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"every route reference resolving did not happen"* ]] || false
  refute_called kubectl "set env"
  refute_called kubectl "delete ingress"
}

# ── gitops-cicd ──────────────────────────────────────────────────────────────

# git clones a seed repo and keeps a copy of each file at every commit.
stub_git() {
  stub_script git <<'STUB'
case "$1" in
  clone)
    mkdir -p "$3/demo" "$3/broken"
    printf 'replicas: 2\nimage: nginx:1.27.3-alpine\n' >"$3/demo/deployment.yaml"
    printf 'kind: Service\n' >"$3/demo/service.yaml"
    printf 'image: nginx:1.27.3-alpine-THIS-TAG-DOES-NOT-EXIST\n' >"$3/broken/deployment.yaml"
    ;;
  rm) rm -f "$2" ;;
  commit)
    n=$(cat "$STUB_DIR/commits" 2>/dev/null || echo 0)
    echo $((n + 1)) >"$STUB_DIR/commits"
    mkdir -p "$STUB_DIR/commit-$n"
    cp -R demo broken "$STUB_DIR/commit-$n/"
    ;;
esac
exit 0
STUB
}

@test "gitops: pushes a new state, watches selfHeal and prune, repairs the broken app in Git" {
  solve_copy gitops-cicd
  stub_git
  kubectl_with <<'STUB'
case "$*" in
  *readyReplicas*) echo 3 ;;
  *"jsonpath={.spec.replicas}"*) echo 3 ;;
  *"get service gitops-demo"*) exit 1 ;;
  *"application gitops-broken -o"*) echo Synced/Healthy ;;
esac
exit 0
STUB
  run "$SOLVE"
  [ "$status" -eq 0 ]
  grep -q "replicas: 3" "$STUB_DIR/commit-0/demo/deployment.yaml"
  grep -q "nginx:1.27.4-alpine" "$STUB_DIR/commit-0/demo/deployment.yaml"
  [ ! -f "$STUB_DIR/commit-1/demo/service.yaml" ]
  grep -qx "image: nginx:1.27.3-alpine" "$STUB_DIR/commit-2/broken/deployment.yaml"
  [ "$(call_count git "push origin main")" -eq 3 ]
  # A sync that does not ask for pruning leaves the Service running.
  [ "$(grep -c 'patch application' "$STUB_LOG")" -eq 3 ]
  [ "$(grep 'patch application' "$STUB_LOG" | grep -c '"prune":true')" -eq 3 ]
  in_order kubectl "patch application gitops-demo" "rollout status deployment/gitops-demo" \
    "scale deployment/gitops-demo --replicas=7" "patch application gitops-demo" "patch application gitops-broken"
}

@test "gitops: fails when ArgoCD never reverts a hand-scaled Deployment" {
  solve_copy gitops-cicd
  stub_git
  kubectl_with <<'STUB'
case "$*" in
  *readyReplicas*) echo 3 ;;
  *"jsonpath={.spec.replicas}"*) echo 7 ;;
esac
exit 0
STUB
  run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"ArgoCD reverting gitops-demo to 3 replicas did not happen"* ]] || false
  [ "$(call_count git "push origin main")" -eq 1 ]
}

# ── llm-inference-serving ────────────────────────────────────────────────────

# llm_root stubs a cluster whose Deployment pods follow REPLICAS_SEQ, one
# "pods:ready" entry per read (a bare number is all ready) and the last one
# repeated, and a Prometheus that answers the k6 rate, the queue and the
# memory peak from RATE, QUEUE and PEAK.
llm_root() {
  solve_copy llm-inference-serving
  export REPLICAS_FILE="$BATS_TEST_TMPDIR/replicas" REPLICAS_READS="$BATS_TEST_TMPDIR/reads"
  printf '%s\n' ${REPLICAS_SEQ:-3 1} >"$REPLICAS_FILE"
  echo 0 >"$REPLICAS_READS"
  kubectl_with <<'STUB'
case "$*" in
  *readyReplicas*)
    n=$(($(cat "$REPLICAS_READS") + 1))
    echo "$n" >"$REPLICAS_READS"
    sed -n "${n}p;\$p" "$REPLICAS_FILE" | head -1 | awk -F: '{ print $1, ($2 == "" ? $1 : $2) }'
    ;;
esac
exit 0
STUB
  stub_script curl <<'STUB'
case "$*" in
  *k6_http_reqs_total*) v=${RATE-5} ;;
  *requests_deferred*) v=${QUEUE-4} ;;
  *container_memory_working_set_bytes*) v=${PEAK-314572800} ;;
esac
[ -n "$v" ] && printf '{"data":{"result":[{"value":[1,"%s"]}]}}' "$v"
exit 0
STUB
}

@test "llm: deploys, sizes memory from the burst's peak, applies the ScaledObject, and waits out and back" {
  llm_root
  run "$SOLVE"
  [ "$status" -eq 0 ]
  [ "$(sed -n 1p "$APPLIED")" = "rendered: manifests/model-server.yaml" ]
  [ "$(tail -1 "$APPLIED")" = "rendered: manifests/scaledobject.yaml" ]
  in_order kubectl "rollout status deployment/llm" \
    "set resources deployment/llm -c server --requests=memory=301Mi --limits=memory=451Mi" \
    "rollout status deployment/llm" "get hpa/keda-hpa-llm"
  [ "$(call_count labctl "traffic start --profile completion --rps 1 --target http://llm.llm-serving.svc.cluster.local:8080/completion")" -eq 2 ]
}

@test "llm: drives the second burst only after the ScaledObject is in place" {
  llm_root
  run "$SOLVE"
  [ "$status" -eq 0 ]
  second=$(grep -n "traffic start" "$STUB_LOG" | tail -1 | cut -d: -f1)
  hpa=$(grep -n "get hpa/keda-hpa-llm" "$STUB_LOG" | cut -d: -f1)
  [ "$hpa" -lt "$second" ]
}

@test "llm: does not size memory before a queue builds under the burst" {
  llm_root
  QUEUE=0 run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"a queue building at the server did not happen"* ]] || false
  refute_called kubectl "set resources"
}

@test "llm: stops when Prometheus has no memory peak to size from" {
  llm_root
  PEAK="" run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"no memory samples"* ]] || false
  refute_called kubectl "set resources"
}

@test "llm: fails when KEDA never scales the server out" {
  REPLICAS_SEQ=1 llm_root
  run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"scaling above one replica did not happen"* ]] || false
}

@test "llm: a scale-down still in flight is not back at one replica" {
  REPLICAS_SEQ="3 3:1" llm_root
  run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"back at one replica did not happen"* ]] || false
}

@test "llm: fails when the server never comes back to one replica" {
  REPLICAS_SEQ=3 llm_root
  run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"back at one replica did not happen"* ]] || false
}

# ── mesh-traffic-management ──────────────────────────────────────────────────

@test "mesh: applies the split, then the fault route, then STRICT mTLS" {
  solve_copy mesh-traffic-management
  kubectl_with <<'STUB'
exit 0
STUB
  run "$SOLVE"
  [ "$status" -eq 0 ]
  [ "$(cat "$APPLIED")" = "$(printf 'rendered: manifests/virtualservice.yaml\nrendered: manifests/fault-injection.yaml\nrendered: manifests/peerauthentication.yaml')" ]
}

# ── node-drain-drill ─────────────────────────────────────────────────────────

drain_cluster() {
  kubectl_with <<'STUB'
case "$*" in
  "-n go-api get pods -o"*) printf 'agent-0\nagent-1\nserver-0\n' ;;
  "get node server-0"*) echo '{"node-role.kubernetes.io/control-plane":"true"}' ;;
  "get node "*) echo '{"kubernetes.io/os":"linux"}' ;;
  *"app.kubernetes.io/name=prometheus"*) echo "${PROMETHEUS_ON:-agent-0}" ;;
esac
exit 0
STUB
}

@test "node-drain: drains a worker with the workload, never the node Prometheus runs on" {
  solve_copy node-drain-drill
  drain_cluster
  run "$SOLVE"
  [ "$status" -eq 0 ]
  grep -q "rendered: manifests/baseline.yaml" "$APPLIED"
  in_order kubectl "cordon agent-1" "drain agent-1 --ignore-daemonsets --delete-emptydir-data" \
    "rollout status deploy/go-api" "uncordon agent-1"
  refute_called kubectl "drain agent-0"
  refute_called kubectl "drain server-0"
}

@test "node-drain: fails rather than drain Prometheus when it shares every worker with the workload" {
  solve_copy node-drain-drill
  drain_cluster
  PROMETHEUS_ON="agent-0 agent-1" run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"also runs Prometheus"* ]] || false
  refute_called kubectl drain
}

# ── observability-sre ────────────────────────────────────────────────────────

@test "observability: wires tracing, drives load, fails readiness until an alert fires, restores it" {
  solve_copy observability-sre
  fake_script observability-sre enable-tracing.sh
  stub_script curl <<'STUB'
printf '{"data":{"result":[{"value":[1,"1"]}]}}'
STUB
  kubectl_with <<'STUB'
case "$*" in
  *"get pods"*) echo go-api-abc ;;
  *containerPort*) echo 8080 ;;
esac
exit 0
STUB
  run "$SOLVE"
  [ "$status" -eq 0 ]
  assert_called enable-tracing.sh "--app go-api --namespace go-api"
  assert_called labctl "traffic start --app go-api --profile steady --rps 25"
  [ "$(call_count kubectl "exec go-api-abc -- wget -qO- localhost:8080/toggle-failure")" -eq 2 ]
}

@test "observability: leaves readiness failing and says so when no alert fires" {
  solve_copy observability-sre
  fake_script observability-sre enable-tracing.sh
  stub_script curl <<'STUB'
printf '{"data":{"result":[{"value":[1,"0"]}]}}'
STUB
  kubectl_with <<'STUB'
case "$*" in *"get pods"*) echo go-api-abc ;; *containerPort*) echo 8080 ;; esac
exit 0
STUB
  run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"a scenario alert firing did not happen"* ]] || false
}

# ── security-compliance ──────────────────────────────────────────────────────

@test "security: fixes the workload, enforces, exempts legacy, serves the lab certificate" {
  solve_copy security-compliance
  kubectl_with <<'STUB'
case "$*" in *"get ingress go-api"*) echo go-api.snowops.localhost ;; esac
exit 0
STUB
  run "$SOLVE"
  [ "$status" -eq 0 ]
  in_order kubectl "patch deployment go-api --type=json" "patch clusterpolicy deny-privilege-escalation" \
    "patch clusterpolicy require-non-root-user" "rollout restart deployment/legacy-reporter" \
    "wait certificate/go-api-tls --for=condition=Ready" "patch ingress go-api"
  assert_called kubectl "runAsNonRoot"
  assert_called kubectl 'go-api.snowops.localhost'
  assert_called kubectl '"secretName":"go-api-tls-secret"'
  [ "$(head -1 "$APPLIED")" = "rendered: manifests/policy-exception.yaml" ]
  [ "$(tail -1 "$APPLIED")" = "rendered: manifests/workload-tls-certificate.yaml" ]
}

# ── supply-chain-security ────────────────────────────────────────────────────

supply_chain_kubectl() {
  kubectl_with <<'STUB'
case "$*" in
  *"{.data.candidate-in-cluster}"*) printf 'registry.supply-chain.svc.cluster.local:5000/go-api@sha256:aaa' ;;
  *"{.data.candidate}"*) printf 'localhost:30500/go-api@sha256:aaa' ;;
  *"get secret cosign-keys"*) [ "${KEYS_EXIST:-no}" = yes ] || exit 1 ;;
  *"containers[0].name"*) printf 'app' ;;
  *"rollout status"*) [ "${ROLLOUT_FAILS:-no}" = no ] || exit 1 ;;
esac
exit 0
STUB
}

@test "supply-chain: scans, signs, applies the policy in Audit, deploys the signed digest, then enforces" {
  solve_copy supply-chain-security
  supply_chain_kubectl
  run "$SOLVE"
  [ "$status" -eq 0 ]
  [ "$(head -1 "$APPLIED")" = "rendered: manifests/trivy-scan-job.yaml" ]
  [ "$(tail -1 "$APPLIED")" = "rendered: manifests/verify-images-policy.yaml" ]
  in_order kubectl "wait job/trivy-scan --for=condition=Complete" \
    "generate-key-pair k8s://supply-chain/cosign-keys" \
    "sign --key k8s://supply-chain/cosign-keys" \
    "wait clusterpolicy/verify-signed-images --for=condition=Ready" \
    "set image deployment/go-api app=localhost:30500/go-api@sha256:aaa" \
    "rollout status deployment/go-api" \
    "patch clusterpolicy verify-signed-images"
  assert_called kubectl "--tlog-upload=false --yes registry.supply-chain.svc.cluster.local:5000/go-api@sha256:aaa"
  assert_called kubectl '"value":"Enforce"'
}

@test "supply-chain: keeps an existing key pair instead of generating another" {
  solve_copy supply-chain-security
  supply_chain_kubectl
  KEYS_EXIST=yes run "$SOLVE"
  [ "$status" -eq 0 ]
  refute_called kubectl "generate-key-pair"
  assert_called kubectl "sign --key k8s://supply-chain/cosign-keys"
}

@test "supply-chain: does not enforce while the signed build has not rolled out" {
  solve_copy supply-chain-security
  supply_chain_kubectl
  ROLLOUT_FAILS=yes run "$SOLVE"
  [ "$status" -ne 0 ]
  refute_called kubectl "patch clusterpolicy"
}

# ── cilium scenarios ─────────────────────────────────────────────────────────

@test "cilium-network-policy closes the namespace, then allows the call Hubble shows dropped" {
  solve_copy cilium-network-policy
  kubectl_with <<'STUB'
case "$*" in
  *"get svc hubble-relay"*) printf 10.96.0.9 ;;
  *"hubble observe --server 10.96.0.9:80"*) echo 'np-shop/stock-sync-1:4 <> np-shop/orders-1:9090 policy-verdict DROPPED' ;;
esac
STUB
  run "$SOLVE"
  assert_success
  in_order kubectl "rollout status deployment/crawler" "hubble observe"
  grep -q "rendered: manifests/default-deny.yaml" "$APPLIED"
  grep -q "rendered: manifests/storefront-reads-orders.yaml" "$APPLIED"
  grep -q "name: stock-sync-egress" "$APPLIED"
  grep -q "name: orders-stock-feed" "$APPLIED"
}

@test "cilium-network-policy stops when Hubble never shows the drop" {
  solve_copy cilium-network-policy
  kubectl_with <<<''
  run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"Hubble showing the dropped stock sync"* ]] || false
  ! grep -q "stock-sync-egress" "$APPLIED"
}

# pin_cilium gives the scratch root the version file the Cilium solves read.
pin_cilium() {
  mkdir -p "$SCRATCH/config"
  echo 'CILIUM_CHART_VERSION=9.9.9' >"$SCRATCH/config/versions.env"
}

@test "pod-traffic-encryption turns on pod encryption, then node encryption, at the pinned version" {
  solve_copy pod-traffic-encryption
  pin_cilium
  stub_command kubectl
  stub_command helm
  run "$SOLVE"
  assert_success
  in_order helm "--version 9.9.9 -n kube-system --reuse-values --set encryption.enabled=true" "--set encryption.nodeEncryption=true"
  assert_call_count kubectl 2 "rollout status daemonset/cilium"
}

@test "cluster-edge-routing opens the way out first, then announces the Service" {
  solve_copy cluster-edge-routing
  kubectl_with <<'STUB'
case "$*" in
  *"{.data.partner-allows}"*) printf 172.18.0.4 ;;
  *"get nodes"*) printf 'w1 172.18.0.3 fc00::3\nw2 172.18.0.4 fc00::4\n' ;;
  *"exec deploy/checkout"*) echo 'welcome 172.18.0.4' ;;
esac
STUB
  stub_script docker <<<"echo 'B>* 192.0.2.16/32 [20/0] via 172.18.0.3'"
  run "$SOLVE"
  assert_success
  assert_called kubectl "label node w2 snowops.net/egress=true"
  in_order kubectl "label node" "exec deploy/checkout" 'patch service catalog -p {"spec":{"externalTrafficPolicy":"Local"}}'
  for file in egress-gateway address-pool bgp; do grep -q "rendered: manifests/$file.yaml" "$APPLIED"; done
}

@test "cluster-edge-routing stops when the partner never lets checkout in" {
  solve_copy cluster-edge-routing
  kubectl_with <<<''
  stub_command docker
  run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"the partner letting checkout in"* ]] || false
}

@test "cni-from-scratch installs the plugin, then removes kube-proxy and its rules from every node" {
  solve_copy cni-from-scratch
  pin_cilium
  stub_script kubectl <<'STUB'
case "$*" in
  *"control-plane"*) printf 172.18.0.2 ;;
  *"get nodes"*) printf 'cp w1' ;;
esac
STUB
  stub_script helm <<<'cat >/dev/null'
  stub_command docker
  run "$SOLVE"
  assert_success
  assert_called helm "install cilium cilium --repo https://helm.cilium.io --version 9.9.9"
  in_order kubectl "wait --for=condition=Ready nodes" "delete daemonset,configmap kube-proxy"
  assert_called docker "exec cp sh -c iptables-save | grep -v KUBE- | iptables-restore"
  assert_called docker "exec w1 sh -c iptables-save"
}

@test "cluster-dns-routing forwards the zone to the company server's address, then patches the exporter" {
  solve_copy cluster-dns-routing
  stub_script labctl <<'STUB'
case "$*" in
  *coredns-corefile*) echo 'forward . <corp-dns-ip>' ;;
  *exporter-dns*) echo 'ndots patch' ;;
esac
STUB
  stub_script kubectl <<'STUB'
case "$*" in
  *"get service corp-dns"*) printf 10.96.0.53 ;;
  "apply --server-side"*) cat >>"$APPLIED" ;;
esac
STUB
  run "$SOLVE"
  assert_success
  grep -q "forward . 10.96.0.53" "$APPLIED"
  in_order kubectl "rollout restart deployment/coredns" "patch deployment exporter --patch ndots patch"
}

@test "second-pod-network attaches each pod with its own address" {
  solve_copy second-pod-network
  kubectl_with <<<''
  stub_script labctl <<<'echo "ips 10.50.0.10/24"'
  run "$SOLVE"
  assert_success
  assert_called kubectl "patch deployment store --patch ips 10.50.0.10/24"
  assert_called kubectl "patch deployment backup --patch ips 10.50.0.20/24"
}

@test "mesh-service-identity writes a rule for reports from the one for checkout" {
  solve_copy mesh-service-identity
  kubectl_with <<<''
  stub_script labctl <<<'cat "'"$ROOT"'/scenarios/mesh-service-identity/$4"'
  run "$SOLVE"
  assert_success
  grep -q "mode: STRICT" "$APPLIED"
  grep -q "name: allow-nothing" "$APPLIED"
  grep -q "sa/checkout" "$APPLIED"
  grep -q "sa/reports" "$APPLIED"
  grep -q '"/report"' "$APPLIED"
}

@test "service-across-clusters connects the clusters, then shares both Services" {
  solve_copy service-across-clusters
  pin_cilium
  stub_script kubectl <<'STUB'
case "$*" in
  *west-brief*) printf 172.18.0.9 ;;
  *"http://stock/hostname"*) echo stock-abc ;;
esac
STUB
  stub_script labctl <<<'echo "ips: [<west-ip>]"'
  stub_script helm <<<'cat >>"$APPLIED"'
  run "$SOLVE"
  assert_success
  grep -q "172.18.0.9" "$APPLIED"
  assert_called helm "--version 9.9.9 -n kube-system --reuse-values"
  in_order kubectl "deployment/clustermesh-apiserver" "annotate service stock catalog service.cilium.io/global=true" "catalog service.cilium.io/affinity=local"
}

@test "trace-dropped-packets gives the agent the whole pod network" {
  solve_copy trace-dropped-packets
  stub_script kubectl <<'STUB'
case "$*" in
  *kubeadm-config*) printf 'networking:\n  podSubnet: 10.244.0.0/16\n' ;;
  *"app=till"*) echo pod/till-1 ;;
  *"app=ledger"*) echo 10.244.1.2 ;;
esac
STUB
  run "$SOLVE"
  assert_success
  in_order kubectl '{"data":{"pod-ranges":"10.244.0.0/16"}}' "rollout restart daemonset/node-guard" "http://10.244.1.2:7400/hostname"
}

@test "llm-inference-routing moves the chat only when the gateway answers" {
  solve_copy llm-inference-routing
  kubectl_with <<<''
  run "$SOLVE"
  assert_success
  for file in pool gateway; do grep -q "rendered: manifests/$file.yaml" "$APPLIED"; done
  in_order kubectl "http://chat-istio/v1/chat/completions" "CHAT_URL=http://chat-istio.llm-lab"
}

@test "every scenario has a solve script" {
  for dir in "$ROOT"/scenarios/*/; do
    [ -f "$dir/scenario.yaml" ] || continue
    [ -x "$dir/test/solve.sh" ] || { echo "$(basename "$dir") has no test/solve.sh"; false; }
  done
}

@test "service-types exposes catalog and fills in the addresses the callers were given" {
  solve_copy service-types
  kubectl_with <<'STUB'
case "$*" in
  *"{.data.outside-container}"*) printf lab-outside ;;
  *"{.data."*) printf 172.18.255.224/28 ;;
  *"ingress[0].ip"*) printf 172.18.255.225 ;;
esac
STUB
  stub_script docker <<<'printf web-a'
  run "$SOLVE"
  assert_success
  assert_called kubectl "expose deployment catalog --port=80 --target-port=8080"
  for file in search stock web billing; do grep -q "rendered: manifests/$file.yaml" "$APPLIED"; done
  stub_script docker <<<'exit 7'
  run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"a customer reaching web"* ]] || false
}

@test "egress-by-domain-name adds the receipts pattern to the lookup and to the connection" {
  solve_copy egress-by-domain-name
  stub_script labctl <<<"cat '$ROOT/scenarios/egress-by-domain-name/manifests/checkout-egress.yaml'"
  kubectl_with <<<''
  run "$SOLVE"
  assert_success
  [ "$(grep -c 'matchPattern: "\*.receipts.payhub.example"' "$APPLIED")" -eq 2 ]
  [ "$(grep -c 'matchName: api.payhub.example' "$APPLIED")" -eq 2 ]
}

@test "network-latency-metrics sees both alerts fire before it fixes anything" {
  solve_copy network-latency-metrics
  kubectl_with <<<'case "$*" in *"app=stock -o"*) printf w2 ;; esac'
  stub_script curl <<<"printf '{\"value\":[1,\"1\"]}'"
  run "$SOLVE"
  assert_success
  in_order kubectl "cordon w2" "delete pod -l app=stock" '"value":"8080"'
  stub_script curl <<<"printf '{}'"
  : >"$STUB_LOG"
  run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"the alert for the slow path to stock"* ]] || false
  refute_called kubectl "cordon"
}

@test "mesh-access-logs turns the log on, then fixes the three routes at their cause" {
  solve_copy mesh-access-logs
  kubectl_with <<<''
  run "$SOLVE"
  assert_success
  grep -q "rendered: manifests/access-logs.yaml" "$APPLIED"
  assert_called kubectl '"value":"v1"'
  assert_called kubectl '"value":"3s"'
  assert_called kubectl "ISTIO_MUTUAL"
  kubectl_with <<<'case "$*" in *"http://invoices"*) exit 22 ;; esac'
  run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"invoices answering"* ]] || false
}

@test "pod-ip-exhaustion changes the plan first, then moves one node after the other" {
  solve_copy pod-ip-exhaustion
  pin_cilium
  stub_script helm <<<'cat >/dev/null'
  stub_script kubectl <<'STUB'
case "$*" in
  *"get nodes"*) printf 'w1 w2' ;;
  *"get ciliumnode "*) printf 10.61.0.0/25 ;;
  *"spec.nodeName=w1 --no-headers"*) printf 'ip-lab web-1 10.60.0.5\nkube-system etcd 172.18.0.2\n' ;;
esac
STUB
  run "$SOLVE"
  assert_success
  assert_called helm "--reuse-values"
  in_order kubectl "delete ciliumnode w1" "-n ip-lab delete pod web-1" "delete ciliumnode w2"
  refute_called kubectl "delete pod etcd"
}

@test "prom asks on the lab's own HTTP port, and on port 80 when none is set" {
  # shellcheck disable=SC1091
  . "$ROOT/src/test/cluster/solve-lib.sh"
  stub_script curl <<<''
  unset PROMETHEUS_URL INGRESS_URL_SUFFIX DOMAIN_SUFFIX
  export CLUSTER_NAME=lab
  HTTP_PORT=8080 prom up
  assert_called curl "http://prometheus.lab.localhost:8080/api/v1/query"
  : >"$STUB_LOG"
  HTTP_PORT='' prom up
  assert_called curl "http://prometheus.lab.localhost/api/v1/query"
}

@test "kubernetes-network-policy writes a policy for each rule, and corrects the one that was there" {
  solve_copy kubernetes-network-policy
  kubectl_with <<<'case "$*" in *"{.data.bank-servers}"*) printf "172.18.0.7 172.18.0.8" ;; esac'
  run "$SOLVE"
  assert_success
  for file in default-deny web-to-api api-to-bank; do grep -q "rendered: manifests/$file.yaml" "$APPLIED"; done
  for name in customers-call-web api-calls-db db-takes-api ops-metrics; do grep -q "name: $name" "$APPLIED"; done
  assert_called kubectl "http://172.18.0.7:8443/hostname"
  kubectl_with <<<'case "$*" in *"http://db:5432"*) exit 28 ;; esac'
  run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"db answering api"* ]] || false
}

@test "trace-slow-hop turns tracing on, repairs the headers and takes the delay out" {
  solve_copy trace-slow-hop
  kubectl_with <<<'case "$*" in *show_trace.py*) echo "rates answers" ;; esac'
  run "$SOLVE"
  assert_success
  grep -q "rendered: manifests/tracing.yaml" "$APPLIED"
  assert_called kubectl "HAND_ON_HEADERS=x-request-id traceparent tracestate"
  assert_called kubectl "/spec/http/0/fault"
  kubectl_with <<<''
  run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"a trace that reaches rates"* ]] || false
}

@test "disaster-recovery backs the volume up before the loss, and waits for an order after the restore" {
  solve_copy disaster-recovery
  kubectl_with <<<'case "$*" in *"logs deploy/customers"*) echo "order 9 accepted, 20 seconds after the one before it" ;; esac'
  run "$SOLVE"
  assert_success
  for round in solved-1 solved-2; do
    in_order kubectl "backup create $round --include-namespaces recovery-shop --default-volumes-to-fs-backup --wait" \
      "delete namespace recovery-shop" "restore create $round --from-backup $round --wait" "rollout status deployment/shop"
  done
  kubectl_with <<<'case "$*" in *"logs deploy/customers"*) echo "order 9 refused" ;; esac'
  run "$SOLVE"
  [ "$status" -ne 0 ]
  [[ "$output" == *"an order in the restored shop"* ]] || false
}
