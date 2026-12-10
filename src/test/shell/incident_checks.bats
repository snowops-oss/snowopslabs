#!/usr/bin/env bats
# SPDX-License-Identifier: Apache-2.0
#
# Detection checks grade a learner's fix. Each one is run against the state of
# a solved lab, the state the fault leaves behind, and the wrong fixes that
# silence the symptom without repairing the cause. A check that passes any
# state but the first tells a learner they are done when they are not.

load 'helpers/stub'

setup() {
  stub_setup
  ROOT="$(project_root)"
  export TARGET_NAMESPACE=shop TARGET_WORKLOAD=cart
  export DOMAIN_SUFFIX=lab.test INGRESS_URL_SUFFIX=lab.test:8081
  stub_script curl <<'STUB'
if [ "${HTTP_CODE:-200}" = "000" ]; then printf '000'; exit 7; fi
printf '%s' "${HTTP_CODE:-200}"
STUB
}

teardown() {
  stub_teardown
}

check() {
  run bash "$ROOT/incidents/$1/checks/resolved.sh"
}

# ── A workload that must be serving: crashloop-bad-config, bad-deploy-rollout ──

# REPLICAS, READY and ROLLED_OUT describe the Deployment the check asks about.
workload_stub() {
  stub_script kubectl <<'STUB'
case "$*" in
  *"rollout status"*) [ "${ROLLED_OUT:-yes}" = yes ] || exit 1 ;;
  *"get deploy"*"serviceAccountName"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    printf 'pod-reporter:%s' "${RUNS_AS-pod-reporter}"
    ;;
  *"get deploy"*"jsonpath={.spec.replicas}"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    echo "${REPLICAS:-2}"
    ;;
  *"get deploy"*"jsonpath={.status.readyReplicas}"*) echo "${READY-2}" ;;
  *"get pods"*) echo "cart-7d9f-abcde   false   CrashLoopBackOff   7" ;;
esac
STUB
}

serving_checks() {
  echo crashloop-bad-config
  echo bad-deploy-rollout
}

@test "serving checks pass when every replica is ready after a completed rollout" {
  workload_stub
  for fault in $(serving_checks); do
    check "$fault"
    [ "$status" -eq 0 ] || { echo "$fault: $output"; return 1; }
  done
}

@test "serving checks fail while the fault is in: the rollout has not completed" {
  workload_stub
  for fault in $(serving_checks); do
    ROLLED_OUT=no READY="" check "$fault"
    [ "$status" -ne 0 ] || { echo "$fault passed a stalled rollout"; return 1; }
    [[ "$output" == *"rollout of shop/cart has not completed"* ]] || false
    [[ "$output" == *"CrashLoopBackOff"* ]] || false
  done
}

@test "serving checks fail the wrong fix: scaled to zero" {
  workload_stub
  for fault in $(serving_checks); do
    REPLICAS=0 READY="" check "$fault"
    [ "$status" -ne 0 ] || { echo "$fault passed a workload scaled to zero"; return 1; }
    [[ "$output" == *"scaled to 0 replicas"* ]] || false
  done
}

@test "serving checks fail when fewer replicas are ready than asked for" {
  workload_stub
  for fault in $(serving_checks); do
    REPLICAS=3 READY=1 check "$fault"
    [ "$status" -ne 0 ]
    [[ "$output" == *"1/3 replicas ready"* ]] || false
  done
}

@test "serving checks fail when the workload is gone" {
  workload_stub
  for fault in $(serving_checks); do
    DEPLOY_EXISTS=no check "$fault"
    [ "$status" -ne 0 ]
    [[ "$output" == *"deployment shop/cart not found"* ]] || false
  done
}

# ── oom-kill ──────────────────────────────────────────────────────────────────

# RS lists "<owner>=<pod-template-hash>" for each ReplicaSet scaled above zero;
# TERMINATED and EXIT_CODES are the last-terminated reasons and exit codes of
# the pods in the serving one.
oom_stub() {
  stub_script kubectl <<'STUB'
case "$*" in
  *"rollout status"*) [ "${ROLLED_OUT:-yes}" = yes ] || exit 1 ;;
  *"get deploy"*"serviceAccountName"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    printf 'pod-reporter:%s' "${RUNS_AS-pod-reporter}"
    ;;
  *"get deploy"*"jsonpath={.spec.replicas}"*) echo "${REPLICAS-2}" ;;
  *"get deploy"*"jsonpath={.status.readyReplicas}"*) echo "${READY-2}" ;;
  *"get rs"*) [ -z "${RS-cart=abc123}" ] || printf '%s\n' "${RS-cart=abc123}" ;;
  *"get pods"*"pod-template-hash=abc123"*"terminated.exitCode"*) printf '%s' "${EXIT_CODES:-}" ;;
  *"get pods"*"pod-template-hash=abc123"*) printf '%s' "${TERMINATED:-}" ;;
  *"get pods"*) echo "cart-abc123-xyz   false   OOMKilled   4" ;;
esac
STUB
}

@test "oom-kill passes when the serving pods have not been OOMKilled" {
  oom_stub
  check oom-kill
  [ "$status" -eq 0 ]
}

@test "oom-kill fails while the fault is in: the serving pods are OOMKilled" {
  oom_stub
  TERMINATED="OOMKilled OOMKilled" check oom-kill
  [ "$status" -ne 0 ]
  [[ "$output" == *"OOMKilled"* ]] || false
}

@test "oom-kill fails while the fault is in on a runtime that reports the kill as Error 137" {
  oom_stub
  TERMINATED="Error" EXIT_CODES="137" check oom-kill
  [ "$status" -ne 0 ]
  [[ "$output" == *"exit code 137"* ]] || false
}

@test "oom-kill passes pods that last exited with another code" {
  oom_stub
  TERMINATED="Error Completed" EXIT_CODES="1 0 1137" check oom-kill
  [ "$status" -eq 0 ]
}

@test "oom-kill fails while the rollout is stalled, and shows the pods" {
  oom_stub
  ROLLED_OUT=no check oom-kill
  [ "$status" -ne 0 ]
  [[ "$output" == *"rollout of shop/cart has not completed"* ]] || false
  [[ "$output" == *"cart-abc123-xyz"* ]] || false
}

@test "oom-kill ignores the history of pods outside the serving ReplicaSet" {
  oom_stub
  RS="$(printf 'other=zzz999\ncart=abc123')" check oom-kill
  [ "$status" -eq 0 ]
}

@test "oom-kill fails the wrong fix: scaled to zero, and says so" {
  oom_stub
  REPLICAS=0 READY="" RS="" check oom-kill
  [ "$status" -ne 0 ]
  [[ "$output" == *"scaled to 0 replicas"* ]] || false
}

@test "oom-kill fails with a reason when the serving ReplicaSet cannot be found" {
  oom_stub
  RS="" check oom-kill
  [ "$status" -ne 0 ]
  [[ "$output" == *"cannot find the ReplicaSet serving shop/cart"* ]] || false
}

@test "oom-kill fails when the workload is gone" {
  oom_stub
  REPLICAS="" check oom-kill
  [ "$status" -ne 0 ]
  [[ "$output" == *"deployment shop/cart not found"* ]] || false
}

# ── service-selector-broken ───────────────────────────────────────────────────

selector_stub() {
  stub_script kubectl <<'STUB'
healthy_selector='{"app.kubernetes.io/name":"cart"}'
healthy_labels='{"app.kubernetes.io/name":"cart","tier":"web"}'
case "$*" in
  *"get ingressclass"*) printf '%s' "${INGRESS_CLASS-ingressclass.networking.k8s.io/traefik}" ;;
  *"get svc"*"ports[0].port"*) printf '8080' ;;
  *"get --raw"*) printf '%s\n' "$*" >>"$STUB_DIR/raw.calls"; [ "${PROXY:-ok}" = ok ] || { echo "Error from server (ServiceUnavailable): no endpoints available for service \"cart:8080\"" >&2; exit 1; } ;;
  *"get svc"*"jsonpath={.spec.selector}"*) printf '%s' "${SELECTOR-$healthy_selector}" ;;
  *"get deploy"*"jsonpath={.spec.template.metadata.labels}"*) printf '%s' "${LABELS-$healthy_labels}" ;;
esac
STUB
}

@test "service-selector-broken passes when the Service selects the pod template's labels" {
  selector_stub
  check service-selector-broken
  [ "$status" -eq 0 ]
  [[ "$output" == *"answers 200"* ]] || false
}

@test "service-selector-broken fails while the fault is in, naming the label that differs" {
  selector_stub
  SELECTOR='{"app.kubernetes.io/name":"cart-v2"}' check service-selector-broken
  [ "$status" -ne 0 ]
  [[ "$output" == *'Service wants "cart-v2", pods are labelled "cart"'* ]] || false
}

@test "service-selector-broken fails the wrong fix: a pod relabelled to match, so the URL answers" {
  selector_stub
  SELECTOR='{"app.kubernetes.io/name":"cart-v2"}' HTTP_CODE=200 check service-selector-broken
  [ "$status" -ne 0 ]
}

@test "service-selector-broken fails when one key of several is wrong" {
  selector_stub
  SELECTOR='{"app.kubernetes.io/name":"cart","tier":"api"}' check service-selector-broken
  [ "$status" -ne 0 ]
  [[ "$output" == *'tier: Service wants "api", pods are labelled "web"'* ]] || false
}

@test "service-selector-broken fails the wrong fix: the selector deleted outright" {
  selector_stub
  SELECTOR='{}' check service-selector-broken
  [ "$status" -ne 0 ]
  [[ "$output" == *"no selector at all"* ]] || false
}

@test "service-selector-broken fails when the selector matches but nothing answers" {
  selector_stub
  HTTP_CODE=503 check service-selector-broken
  [ "$status" -ne 0 ]
  [[ "$output" == *"returned 503"* ]] || false
}

# A cluster with no ingress controller has no IngressClass: the Service is asked
# through the API server's service proxy and curl is never called.
@test "service-selector-broken without an ingress passes through the service proxy" {
  selector_stub
  INGRESS_CLASS="" HTTP_CODE=000 check service-selector-broken
  [ "$status" -eq 0 ]
  [[ "$output" == *"answers 200 through the API server's service proxy"* ]] || false
  grep -q "get --raw /api/v1/namespaces/shop/services/cart:8080/proxy/health" "$STUB_DIR/raw.calls"
}

@test "service-selector-broken without an ingress fails while the selector is wrong" {
  selector_stub
  INGRESS_CLASS="" SELECTOR='{"app.kubernetes.io/name":"cart-v2"}' check service-selector-broken
  [ "$status" -ne 0 ]
  [[ "$output" == *'Service wants "cart-v2", pods are labelled "cart"'* ]] || false
  [ ! -e "$STUB_DIR/raw.calls" ]
}

@test "service-selector-broken without an ingress fails when the proxy gets no answer, and says why" {
  selector_stub
  INGRESS_CLASS="" PROXY=down check service-selector-broken
  [ "$status" -ne 0 ]
  [[ "$output" == *"service proxy for shop/cart (/health) returned 000"* ]] || false
  [[ "$output" == *"no endpoints available"* ]] || false
}

@test "service-selector-broken with an ingress still asks the ingress, not the proxy" {
  selector_stub
  HTTP_CODE=503 PROXY=ok check service-selector-broken
  [ "$status" -ne 0 ]
  [[ "$output" == *"http://cart.lab.test:8081/health returned 503"* ]] || false
  [ ! -e "$STUB_DIR/raw.calls" ]
}

# ── stray-pod-behind-service ─────────────────────────────────────────────────

stray_pod_stub() {
  stub_script kubectl <<'STUB'
case "$*" in
  *"rollout status"*) exit 0 ;;
  *"get deploy"*"serviceAccountName"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    printf 'pod-reporter:%s' "${RUNS_AS-pod-reporter}"
    ;;
  *"get deploy"*"jsonpath={.spec.replicas}"*) printf '%s' "${REPLICAS-2}" ;;
  *"get deploy"*"jsonpath={.status.readyReplicas}"*) printf '%s' "${READY-2}" ;;
  *"get svc"*"go-template={{range"*) printf '%s' "${SELECTOR-app.kubernetes.io/name=cart}" ;;
  *"get pods"*"custom-columns=POD"*) printf '%s\n' "${PODS-cart-abc123-xyz abc123 ReplicaSet cart-abc123}" ;;
  *"get rs"*) printf '%s' "${RS_OWNER-cart}" ;;
esac
STUB
}

@test "stray-pod-behind-service passes when selected pods belong to the Deployment and / answers" {
  stray_pod_stub
  check stray-pod-behind-service
  [ "$status" -eq 0 ]
  [[ "$output" == *"every Service-selected pod belongs"* ]] || false
}

@test "stray-pod-behind-service fails while an extra selected pod is not Deployment-owned" {
  stray_pod_stub
  PODS='cart-abc123-xyz abc123 ReplicaSet cart-abc123
cart-debug - None -' check stray-pod-behind-service
  [ "$status" -ne 0 ]
  [[ "$output" == *"not owned by deployment cart"* ]] || false
}

@test "stray-pod-behind-service fails the wrong fix: ingress answers but the stray pod remains selected" {
  stray_pod_stub
  PODS='cart-abc123-xyz abc123 ReplicaSet cart-abc123
cart-debug - None -' HTTP_CODE=200 check stray-pod-behind-service
  [ "$status" -ne 0 ]
}

@test "stray-pod-behind-service passes after the stray pod is relabelled away" {
  stray_pod_stub
  PODS='cart-abc123-xyz abc123 ReplicaSet cart-abc123' check stray-pod-behind-service
  [ "$status" -eq 0 ]
}

@test "stray-pod-behind-service fails when its Deployment is scaled to zero" {
  stray_pod_stub
  REPLICAS=0 READY= PODS='' check stray-pod-behind-service
  [ "$status" -ne 0 ]
  [[ "$output" == *"scaled to 0 replicas"* ]] || false
}

# ── network-blackhole ─────────────────────────────────────────────────────────

# POLICIES lists "<name>|<policyTypes>|<ingress rules>" for each NetworkPolicy
# in the workload's namespace.
policy_stub() {
  stub_script kubectl <<'STUB'
case "$*" in
  *"get ingressclass"*) printf '%s' "${INGRESS_CLASS-ingressclass.networking.k8s.io/traefik}" ;;
  *"get svc"*"ports[0].port"*) printf '8080' ;;
  *"get --raw"*) printf '%s\n' "$*" >>"$STUB_DIR/raw.calls"; [ "${PROXY:-ok}" = ok ] || { echo "Error from server (Forbidden): connection refused" >&2; exit 1; } ;;
  *"get networkpolicy"*)
    [ "${CLUSTER:-up}" = up ] || exit 1
    [ -z "${POLICIES:-}" ] || printf '%s\n' "$POLICIES"
    ;;
esac
STUB
}

@test "network-blackhole passes when no policy denies ingress and the app answers" {
  policy_stub
  check network-blackhole
  [ "$status" -eq 0 ]
}

@test "network-blackhole fails while the fault is in, naming the policy" {
  policy_stub
  POLICIES='default-deny-ingress|["Ingress"]|' HTTP_CODE=000 check network-blackhole
  [ "$status" -ne 0 ]
  [[ "$output" == *"default-deny-ingress"* ]] || false
}

@test "network-blackhole fails a deny-all policy even while old connections still answer" {
  policy_stub
  POLICIES='default-deny-ingress|["Ingress"]|[]' HTTP_CODE=200 check network-blackhole
  [ "$status" -ne 0 ]
}

@test "network-blackhole passes a policy the learner opened with an allow rule" {
  policy_stub
  POLICIES='default-deny-ingress|["Ingress"]|[{"from":[{"namespaceSelector":{}}]}]' check network-blackhole
  [ "$status" -eq 0 ]
}

@test "network-blackhole leaves another deny baseline with its own allows alone" {
  policy_stub
  POLICIES="$(printf 'default-deny-all|["Ingress","Egress"]|\nallow-ingress-traffic|["Ingress"]|[{"from":[]}]')" \
    check network-blackhole
  [ "$status" -eq 0 ]
}

@test "network-blackhole fails when the policy is gone but the app does not answer" {
  policy_stub
  HTTP_CODE=502 check network-blackhole
  [ "$status" -ne 0 ]
  [[ "$output" == *"returned 502"* ]] || false
}

@test "network-blackhole fails with a reason when the policies cannot be listed" {
  policy_stub
  CLUSTER=down check network-blackhole
  [ "$status" -ne 0 ]
  [[ "$output" == *"could not list the NetworkPolicies in shop"* ]] || false
}

# ── noisy-neighbor ────────────────────────────────────────────────────────────

# LIMITS is one CPU limit per running pod (an empty line for a pod with none).
neighbor_stub() {
  export TARGET_NAMESPACE=labfault-batch TARGET_WORKLOAD=report-batch
  stub_script kubectl <<'STUB'
case "$*" in
  "get deployment"*) [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1 ;;
  *"get deploy"*"serviceAccountName"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    printf 'pod-reporter:%s' "${RUNS_AS-pod-reporter}"
    ;;
  *"get deploy"*"jsonpath={.spec.replicas}"*) echo "${REPLICAS:-2}" ;;
  *"get rs"*) echo "2026-01-01T00:00:00Z ${REPLICAS:-2} abc123" ;;
  *"get pods"*"resources.limits.cpu"*) printf '%s\n' "${LIMITS-}" ;;
  *"get pods"*"nodeName"*) printf 'node-1' ;;
  *"get node"*) printf '%s' "${NODE_CPU:-4}" ;;
esac
STUB
}

@test "noisy-neighbor passes when the batch workload is gone or scaled to zero" {
  neighbor_stub
  DEPLOY_EXISTS=no check noisy-neighbor
  [ "$status" -eq 0 ]
  REPLICAS=0 check noisy-neighbor
  [ "$status" -eq 0 ]
}

@test "noisy-neighbor fails while the fault is in: the pods carry no CPU limit" {
  neighbor_stub
  LIMITS="" check noisy-neighbor
  [ "$status" -ne 0 ]
  [[ "$output" == *"only 0 of 2 pod(s)"* ]] || false
}

@test "noisy-neighbor fails when only some pods are capped" {
  neighbor_stub
  LIMITS="$(printf '500m\n\n')" check noisy-neighbor
  [ "$status" -ne 0 ]
  [[ "$output" == *"only 1 of 2 pod(s)"* ]] || false
}

@test "noisy-neighbor fails the wrong fix: a limit too large to bound anything" {
  neighbor_stub
  LIMITS="$(printf '4\n4')" check noisy-neighbor
  [ "$status" -ne 0 ]
  [[ "$output" == *"too big to be one"* ]] || false
}

@test "noisy-neighbor passes when every pod is capped within half the node" {
  neighbor_stub
  LIMITS="$(printf '500m\n500m')" check noisy-neighbor
  [ "$status" -eq 0 ]
  [[ "$output" == *"capped at 500m, 1000m in total on a 4000m node"* ]] || false
}

# ── pending-unschedulable ─────────────────────────────────────────────────────

# PENDING lists the workload's Pending pods; PODS=fail makes listing them fail.
pending_stub() {
  stub_script kubectl <<'STUB'
case "$*" in
  *"go-template"*) printf '%s' "${SELECTOR-app.kubernetes.io/name=cart,tier=web,}" ;;
  *"get pods -l app.kubernetes.io/name=cart,tier=web --field-selector=status.phase=Pending,spec.nodeName= "*)
    [ "${PODS:-ok}" = ok ] || exit 1
    [ -z "${PENDING:-}" ] || printf '%s\n' $PENDING
    ;;
  *"rollout status"*) [ "${ROLLED_OUT:-yes}" = yes ] || exit 1 ;;
  *"get deploy"*"serviceAccountName"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    printf 'pod-reporter:%s' "${RUNS_AS-pod-reporter}"
    ;;
  *"get deploy"*"jsonpath={.spec.replicas}"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    echo "${REPLICAS:-4}"
    ;;
  *"get deploy"*"jsonpath={.status.readyReplicas}"*) echo "${READY-4}" ;;
  *"get pods"*) echo "cart-7d9f-abcde   true   <none>   0" ;;
esac
STUB
}

@test "pending-unschedulable passes when every replica is scheduled and ready" {
  pending_stub
  check pending-unschedulable
  [ "$status" -eq 0 ]
  [[ "$output" == *"every replica of shop/cart is scheduled and ready"* ]] || false
}

@test "pending-unschedulable fails while the fault is in: replicas are Pending" {
  pending_stub
  PENDING="pod/cart-new-1 pod/cart-new-2 pod/cart-new-3" ROLLED_OUT=no READY=2 check pending-unschedulable
  [ "$status" -ne 0 ]
  [[ "$output" == *"3 pod(s) of shop/cart are Pending"* ]] || false
}

@test "pending-unschedulable fails the wrong fix: scaled back to the old count, one new pod still Pending" {
  pending_stub
  PENDING="pod/cart-new-1" REPLICAS=2 READY=2 ROLLED_OUT=no check pending-unschedulable
  [ "$status" -ne 0 ]
  [[ "$output" == *"1 pod(s) of shop/cart are Pending"* ]] || false
}

@test "pending-unschedulable fails while recreated pods have not finished rolling out" {
  pending_stub
  ROLLED_OUT=no READY=2 check pending-unschedulable
  [ "$status" -ne 0 ]
  [[ "$output" == *"rollout of shop/cart has not completed"* ]] || false
}

@test "pending-unschedulable fails the wrong fix: scaled to zero" {
  pending_stub
  REPLICAS=0 check pending-unschedulable
  [ "$status" -ne 0 ]
  [[ "$output" == *"scaled to 0 replicas"* ]] || false
}

@test "pending-unschedulable fails with a reason when the pods cannot be listed" {
  pending_stub
  PODS=fail check pending-unschedulable
  [ "$status" -ne 0 ]
  [[ "$output" == *"could not list the pods of shop/cart"* ]] || false
}

@test "pending-unschedulable fails with a reason when the selector cannot be read" {
  pending_stub
  SELECTOR="" check pending-unschedulable
  [ "$status" -ne 0 ]
  [[ "$output" == *"cannot read the pod selector of shop/cart"* ]] || false
}

@test "pending-unschedulable fails when the workload is gone" {
  pending_stub
  DEPLOY_EXISTS=no check pending-unschedulable
  [ "$status" -ne 0 ]
  [[ "$output" == *"deployment shop/cart not found"* ]] || false
}

# ── liveness-probe-kill ───────────────────────────────────────────────────────

# PROBE is the container's liveness probe as JSON; PROBE_PATH, PORT and SCHEME
# are its httpGet fields; GET=fail makes the pod answer the path with an error.
liveness_stub() {
  stub_script kubectl <<'STUB'
default_probe='{"httpGet":{}}'
case "$*" in
  *"livenessProbe.httpGet.path}"*) printf '%s' "${PROBE_PATH-/health}" ;;
  *"livenessProbe.httpGet.port}"*) printf '%s' "${PORT-http}" ;;
  *"livenessProbe.httpGet.scheme}"*) printf '%s' "${SCHEME-HTTP}" ;;
  *"livenessProbe}"*) printf '%s' "${PROBE-$default_probe}" ;;
  *'ports[?(@.name=="http")].containerPort}'*) printf '8080' ;;
  *"go-template"*) printf 'app.kubernetes.io/name=cart,' ;;
  *"get pods"*"status.phase=Running"*) printf '%s' "${RUNNING-cart-abc}" ;;
  *"get --raw /api/v1/namespaces/shop/pods/"*) [ "${GET:-ok}" = ok ] || exit 1 ;;
  *"rollout status"*) [ "${ROLLED_OUT:-yes}" = yes ] || exit 1 ;;
  *"get deploy"*"serviceAccountName"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    printf 'pod-reporter:%s' "${RUNS_AS-pod-reporter}"
    ;;
  *"get deploy"*"jsonpath={.spec.replicas}"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    echo "${REPLICAS:-1}"
    ;;
  *"get deploy"*"jsonpath={.status.readyReplicas}"*) echo "${READY-1}" ;;
  *"get pods"*) echo "cart-abc   false   <none>   4" ;;
esac
STUB
}

@test "liveness-probe-kill passes when the probe's path answers and every replica is ready" {
  liveness_stub
  check liveness-probe-kill
  [ "$status" -eq 0 ]
  assert_called kubectl "get --raw /api/v1/namespaces/shop/pods/cart-abc:8080/proxy/health"
}

@test "liveness-probe-kill fails while the fault is in: the probe's path does not answer" {
  liveness_stub
  PROBE_PATH=/healthz GET=fail check liveness-probe-kill
  [ "$status" -ne 0 ]
  [[ "$output" == *"GET /healthz on port 8080) does not succeed on cart-abc"* ]] || false
}

@test "liveness-probe-kill fails the wrong fix: a longer delay on a path that still 404s" {
  liveness_stub
  PROBE='{"httpGet":{"path":"/healthz"},"initialDelaySeconds":600}' PROBE_PATH=/healthz GET=fail \
    check liveness-probe-kill
  [ "$status" -ne 0 ]
}

@test "liveness-probe-kill fails the wrong fix: the probe deleted" {
  liveness_stub
  PROBE="" PROBE_PATH="" check liveness-probe-kill
  [ "$status" -ne 0 ]
  [[ "$output" == *"has no liveness probe"* ]] || false
}

@test "liveness-probe-kill passes a probe that is not HTTP" {
  liveness_stub
  PROBE='{"tcpSocket":{"port":8080}}' PROBE_PATH="" check liveness-probe-kill
  [ "$status" -eq 0 ]
  refute_called kubectl "get --raw"
}

@test "liveness-probe-kill asks a numbered port and an HTTPS probe the way the kubelet does" {
  liveness_stub
  PORT=9443 SCHEME=HTTPS check liveness-probe-kill
  [ "$status" -eq 0 ]
  assert_called kubectl "get --raw /api/v1/namespaces/shop/pods/https:cart-abc:9443/proxy/health"
}

@test "liveness-probe-kill fails with a reason when the probe names an undeclared port" {
  liveness_stub
  PORT=metrics check liveness-probe-kill
  [ "$status" -ne 0 ]
  [[ "$output" == *"names a port the container does not declare"* ]] || false
}

@test "liveness-probe-kill fails with a reason when no pod is running to try the probe on" {
  liveness_stub
  RUNNING="" check liveness-probe-kill
  [ "$status" -ne 0 ]
  [[ "$output" == *"no pod of shop/cart is running"* ]] || false
}

@test "liveness-probe-kill fails while the rollout has not completed" {
  liveness_stub
  ROLLED_OUT=no READY=0 check liveness-probe-kill
  [ "$status" -ne 0 ]
  [[ "$output" == *"rollout of shop/cart has not completed"* ]] || false
}

@test "liveness-probe-kill fails the wrong fix: scaled to zero" {
  liveness_stub
  REPLICAS=0 check liveness-probe-kill
  [ "$status" -ne 0 ]
  [[ "$output" == *"scaled to 0 replicas"* ]] || false
}

@test "liveness-probe-kill fails when the workload is gone" {
  liveness_stub
  DEPLOY_EXISTS=no check liveness-probe-kill
  [ "$status" -ne 0 ]
  [[ "$output" == *"deployment shop/cart not found"* ]] || false
}

# ── probe-misconfigured ───────────────────────────────────────────────────────

# PROBE is the container's readiness probe as JSON; PROBE_PATH, PORT and
# SCHEME are its httpGet fields; GET=fail makes the pod answer the path with
# an error.
readiness_stub() {
  stub_script kubectl <<'STUB'
default_probe='{"httpGet":{}}'
case "$*" in
  *"readinessProbe.httpGet.path}"*) printf '%s' "${PROBE_PATH-/ready}" ;;
  *"readinessProbe.httpGet.port}"*) printf '%s' "${PORT-http}" ;;
  *"readinessProbe.httpGet.scheme}"*) printf '%s' "${SCHEME-HTTP}" ;;
  *"readinessProbe}"*) printf '%s' "${PROBE-$default_probe}" ;;
  *'ports[?(@.name=="http")].containerPort}'*) printf '8080' ;;
  *"go-template"*) printf 'app.kubernetes.io/name=cart,' ;;
  *"get pods"*"status.phase=Running"*) printf '%s' "${RUNNING-cart-abc}" ;;
  *"get --raw /api/v1/namespaces/shop/pods/"*) [ "${GET:-ok}" = ok ] || exit 1 ;;
  *"rollout status"*) [ "${ROLLED_OUT:-yes}" = yes ] || exit 1 ;;
  *"get deploy"*"serviceAccountName"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    printf 'pod-reporter:%s' "${RUNS_AS-pod-reporter}"
    ;;
  *"get deploy"*"jsonpath={.spec.replicas}"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    echo "${REPLICAS:-1}"
    ;;
  *"get deploy"*"jsonpath={.status.readyReplicas}"*) echo "${READY-1}" ;;
  *"get pods"*) echo "cart-abc   false   <none>   0" ;;
esac
STUB
}

@test "probe-misconfigured passes when the probe's path answers and every replica is ready" {
  readiness_stub
  check probe-misconfigured
  [ "$status" -eq 0 ]
  assert_called kubectl "get --raw /api/v1/namespaces/shop/pods/cart-abc:8080/proxy/ready"
}

@test "probe-misconfigured fails while the fault is in: the probe's path does not answer" {
  readiness_stub
  PROBE_PATH=/healthz GET=fail check probe-misconfigured
  [ "$status" -ne 0 ]
  [[ "$output" == *"GET /healthz on port 8080) does not succeed on cart-abc"* ]] || false
}

@test "probe-misconfigured fails the wrong fix: a longer delay on a path that still 404s" {
  readiness_stub
  PROBE='{"httpGet":{"path":"/healthz"},"initialDelaySeconds":600}' PROBE_PATH=/healthz GET=fail \
    check probe-misconfigured
  [ "$status" -ne 0 ]
}

@test "probe-misconfigured fails the wrong fix: the probe deleted" {
  readiness_stub
  PROBE="" PROBE_PATH="" check probe-misconfigured
  [ "$status" -ne 0 ]
  [[ "$output" == *"has no readiness probe"* ]] || false
}

@test "probe-misconfigured passes a probe that is not HTTP" {
  readiness_stub
  PROBE='{"tcpSocket":{"port":8080}}' PROBE_PATH="" check probe-misconfigured
  [ "$status" -eq 0 ]
  refute_called kubectl "get --raw"
}

@test "probe-misconfigured asks a numbered port and an HTTPS probe the way the kubelet does" {
  readiness_stub
  PORT=9443 SCHEME=HTTPS check probe-misconfigured
  [ "$status" -eq 0 ]
  assert_called kubectl "get --raw /api/v1/namespaces/shop/pods/https:cart-abc:9443/proxy/ready"
}

@test "probe-misconfigured fails with a reason when the probe names an undeclared port" {
  readiness_stub
  PORT=metrics check probe-misconfigured
  [ "$status" -ne 0 ]
  [[ "$output" == *"names a port the container does not declare"* ]] || false
}

@test "probe-misconfigured fails with a reason when no pod is running to try the probe on" {
  readiness_stub
  RUNNING="" check probe-misconfigured
  [ "$status" -ne 0 ]
  [[ "$output" == *"no pod of shop/cart is running"* ]] || false
}

@test "probe-misconfigured fails while the rollout has not completed" {
  readiness_stub
  ROLLED_OUT=no READY=0 check probe-misconfigured
  [ "$status" -ne 0 ]
  [[ "$output" == *"rollout of shop/cart has not completed"* ]] || false
}

@test "probe-misconfigured fails the wrong fix: scaled to zero" {
  readiness_stub
  REPLICAS=0 check probe-misconfigured
  [ "$status" -ne 0 ]
  [[ "$output" == *"scaled to 0 replicas"* ]] || false
}

@test "probe-misconfigured fails when the workload is gone" {
  readiness_stub
  DEPLOY_EXISTS=no check probe-misconfigured
  [ "$status" -ne 0 ]
  [[ "$output" == *"deployment shop/cart not found"* ]] || false
}

# ── missing-secret-key ────────────────────────────────────────────────────────

# REFS is "<env>|<secret>|<key>" per variable, KEYS the Secret's keys, and
# RECORDED the variable the fault's record names.
secret_stub() {
  stub_script kubectl <<'STUB'
default_refs="$(printf 'PORT||\nAPI_TOKEN|cart-secret|api-token')"
case "$*" in
  *"get configmap labfault-missing-secret-key"*"data.env}"*) printf '%s' "${RECORDED-}" ;;
  *"secretKeyRef.key}"*) [ "${ENV_READ:-ok}" = ok ] || exit 1; printf '%s\n' "${REFS-$default_refs}" ;;
  *"get secret cart-secret"*"go-template"*) printf '%s\n' "${KEYS-api-token}" ;;
  *"rollout status"*) [ "${ROLLED_OUT:-yes}" = yes ] || exit 1 ;;
  *"get deploy"*"serviceAccountName"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    printf 'pod-reporter:%s' "${RUNS_AS-pod-reporter}"
    ;;
  *"get deploy"*"jsonpath={.spec.replicas}"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    echo "${REPLICAS:-1}"
    ;;
  *"get deploy"*"jsonpath={.status.readyReplicas}"*) echo "${READY-1}" ;;
  *"get pods"*) echo "cart-abc   false   CreateContainerConfigError   0" ;;
esac
STUB
}

@test "missing-secret-key passes when every Secret key it reads exists and the replicas are ready" {
  secret_stub
  RECORDED=API_TOKEN check missing-secret-key
  [ "$status" -eq 0 ]
}

@test "missing-secret-key fails while the fault is in, showing only what get pods shows" {
  secret_stub
  RECORDED=API_TOKEN KEYS=API_TOKEN ROLLED_OUT=no READY=0 check missing-secret-key
  [ "$status" -ne 0 ]
  [[ "$output" == *"rollout of shop/cart has not completed"* ]] || false
  [[ "$output" == *"CreateContainerConfigError"* ]] || false
  [[ "$output" != *"api-token"* ]] || false
}

@test "missing-secret-key passes when the reference names the key the Secret has now" {
  secret_stub
  RECORDED=API_TOKEN REFS="API_TOKEN|cart-secret|API_TOKEN" KEYS=API_TOKEN check missing-secret-key
  [ "$status" -eq 0 ]
}

@test "missing-secret-key fails the wrong fix: the reference marked optional, pods up without the key" {
  secret_stub
  RECORDED=API_TOKEN KEYS=API_TOKEN check missing-secret-key
  [ "$status" -ne 0 ]
  [[ "$output" == *'API_TOKEN reads key "api-token" of Secret cart-secret, which does not have it'* ]] || false
}

@test "missing-secret-key fails the wrong fix: the variable removed" {
  secret_stub
  RECORDED=API_TOKEN REFS="PORT||" KEYS=API_TOKEN check missing-secret-key
  [ "$status" -ne 0 ]
  [[ "$output" == *"API_TOKEN no longer comes from a Secret"* ]] || false
}

@test "missing-secret-key fails the wrong fix: the value hardcoded in the pod template" {
  secret_stub
  RECORDED=API_TOKEN REFS="$(printf 'PORT||\nAPI_TOKEN||')" KEYS=API_TOKEN check missing-secret-key
  [ "$status" -ne 0 ]
  [[ "$output" == *"API_TOKEN no longer comes from a Secret"* ]] || false
}

@test "missing-secret-key passes a healthy lab with no record" {
  secret_stub
  check missing-secret-key
  [ "$status" -eq 0 ]
}

@test "missing-secret-key fails with a reason when the environment cannot be read" {
  secret_stub
  ENV_READ=fail check missing-secret-key
  [ "$status" -ne 0 ]
  [[ "$output" == *"could not read the environment of shop/cart"* ]] || false
}

@test "missing-secret-key fails the wrong fix: scaled to zero" {
  secret_stub
  REPLICAS=0 check missing-secret-key
  [ "$status" -ne 0 ]
  [[ "$output" == *"scaled to 0 replicas"* ]] || false
}

@test "missing-secret-key fails when the workload is gone" {
  secret_stub
  DEPLOY_EXISTS=no check missing-secret-key
  [ "$status" -ne 0 ]
  [[ "$output" == *"deployment shop/cart not found"* ]] || false
}

# ── cpu-throttling ────────────────────────────────────────────────────────────

# LIMIT is the container's CPU limit; DEMAND and ORIGINAL come from the record.
throttle_stub() {
  stub_script kubectl <<'STUB'
case "$*" in
  *"get configmap labfault-cpu-throttling"*"demand-millicores}"*) printf '%s' "${DEMAND-40}" ;;
  *"get configmap labfault-cpu-throttling"*"original-limit}"*) printf '%s' "${ORIGINAL-200m}" ;;
  *"resources.limits.cpu}"*) printf '%s' "${LIMIT-200m}" ;;
  *"rollout status"*) [ "${ROLLED_OUT:-yes}" = yes ] || exit 1 ;;
  *"get deploy"*"serviceAccountName"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    printf 'pod-reporter:%s' "${RUNS_AS-pod-reporter}"
    ;;
  *"get deploy"*"jsonpath={.spec.replicas}"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    echo "${REPLICAS:-1}"
    ;;
  *"get deploy"*"jsonpath={.status.readyReplicas}"*) echo "${READY-${REPLICAS:-1}}" ;;
  *"get pods"*) echo "cart-abc   false   <none>   0" ;;
esac
STUB
}

@test "cpu-throttling passes when the limit has headroom over the measured demand" {
  throttle_stub
  check cpu-throttling
  [ "$status" -eq 0 ]
  LIMIT=80m check cpu-throttling
  [ "$status" -eq 0 ]
}

@test "cpu-throttling fails while the fault is in: the limit is a third of the demand" {
  throttle_stub
  LIMIT=13m check cpu-throttling
  [ "$status" -ne 0 ]
  [[ "$output" == *"not sized for the load it serves"* ]] || false
}

@test "cpu-throttling fails a half fix: a limit below twice the demand" {
  throttle_stub
  LIMIT=79m check cpu-throttling
  [ "$status" -ne 0 ]
}

@test "cpu-throttling fails the wrong fix: scaled out under the same low limit" {
  throttle_stub
  LIMIT=13m REPLICAS=4 check cpu-throttling
  [ "$status" -ne 0 ]
}

@test "cpu-throttling passes with the limit removed" {
  throttle_stub
  LIMIT="" check cpu-throttling
  [ "$status" -eq 0 ]
}

@test "cpu-throttling passes a rollback to an original limit below the usual headroom" {
  throttle_stub
  DEMAND=40 ORIGINAL=60m LIMIT=60m check cpu-throttling
  [ "$status" -eq 0 ]
}

@test "cpu-throttling passes a healthy lab with no record" {
  throttle_stub
  DEMAND="" ORIGINAL="" LIMIT=13m check cpu-throttling
  [ "$status" -eq 0 ]
}

@test "cpu-throttling fails while the rollout has not completed" {
  throttle_stub
  ROLLED_OUT=no READY=0 check cpu-throttling
  [ "$status" -ne 0 ]
  [[ "$output" == *"rollout of shop/cart has not completed"* ]] || false
}

@test "cpu-throttling fails the wrong fix: scaled to zero" {
  throttle_stub
  REPLICAS=0 check cpu-throttling
  [ "$status" -ne 0 ]
  [[ "$output" == *"scaled to 0 replicas"* ]] || false
}

@test "cpu-throttling fails when the workload is gone" {
  throttle_stub
  DEPLOY_EXISTS=no check cpu-throttling
  [ "$status" -ne 0 ]
  [[ "$output" == *"deployment shop/cart not found"* ]] || false
}

# ── dns-egress-blocked ────────────────────────────────────────────────────────

# POLICIES is "<name>|<policyTypes>|<egress rules>" per policy; UPSTREAM the
# app's UPSTREAM_URL; RECORDED the upstream the fault's record names.
egress_stub() {
  stub_script kubectl <<'STUB'
url=http://echo-server.echo-server.svc.cluster.local:8080/
baseline='default-deny-egress|["Egress"]|[{"ports":[{"port":8080,"protocol":"TCP"}]},{"ports":[{"port":53,"protocol":"UDP"}]}]'
case "$*" in
  *"get configmap labfault-dns-egress-blocked"*"data.upstream}"*) printf '%s' "${RECORDED-$url}" ;;
  *'env[?(@.name=="UPSTREAM_URL")].value}'*) printf '%s' "${UPSTREAM-$url}" ;;
  *"get networkpolicy"*)
    [ "${CLUSTER:-up}" = up ] || exit 1
    [ -z "${POLICIES-$baseline}" ] || printf '%s\n' "${POLICIES-$baseline}"
    ;;
  *"go-template"*) printf 'app.kubernetes.io/name=cart,' ;;
  *"get pods"*"status.phase=Running"*) printf '%s' "${RUNNING-cart-abc}" ;;
  *"containers[0].ports[0].containerPort}"*) printf '8080' ;;
  *"get --raw /api/v1/namespaces/shop/pods/cart-abc:8080/proxy/"*)
    [ "${GET:-ok}" = ok ] || exit 1
    printf '%s' "${BODY-{\"service\":\"cart\",\"upstreamStatus\":200\}}"
    ;;
  *"rollout status"*) [ "${ROLLED_OUT:-yes}" = yes ] || exit 1 ;;
  *"get deploy"*"serviceAccountName"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    printf 'pod-reporter:%s' "${RUNS_AS-pod-reporter}"
    ;;
  *"get deploy"*"jsonpath={.spec.replicas}"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    echo "${REPLICAS:-1}"
    ;;
  *"get deploy"*"jsonpath={.status.readyReplicas}"*) echo "${READY-1}" ;;
  *"get pods"*) echo "cart-abc   true   <none>   0" ;;
esac
STUB
}

# An image older than UPSTREAM_URL ignores it and answers 200 without calling
# anything, which is a lab where the fault never happened, not a fix.
@test "dns-egress-blocked fails an app that answers without calling its upstream" {
  egress_stub
  BODY='{"service":"cart"}' check dns-egress-blocked
  [ "$status" -ne 0 ]
  [[ "$output" == *"answers without calling its upstream"* ]] || false
  [[ "$output" == *"labctl app build cart"* ]] || false
}

@test "dns-egress-blocked passes when the app reaches its upstream by name behind an egress baseline" {
  egress_stub
  check dns-egress-blocked
  [ "$status" -eq 0 ]
}

@test "dns-egress-blocked fails while the fault is in: a request that calls the upstream fails" {
  egress_stub
  GET=fail check dns-egress-blocked
  [ "$status" -ne 0 ]
  [[ "$output" == *"calls its upstream still fails on cart-abc"* ]] || false
}

@test "dns-egress-blocked passes a DNS rule in a policy of its own" {
  egress_stub
  POLICIES="$(printf 'default-deny-egress|["Egress"]|[{"ports":[{"port":8080}]}]\nallow-dns|["Egress"]|[{"ports":[{"port":53,"protocol":"UDP"}],"to":[{"namespaceSelector":{}}]}]')" \
    check dns-egress-blocked
  [ "$status" -eq 0 ]
}

@test "dns-egress-blocked fails the wrong fix: the egress policy deleted" {
  egress_stub
  POLICIES="" check dns-egress-blocked
  [ "$status" -ne 0 ]
  [[ "$output" == *"nothing restricts egress from shop any more"* ]] || false
}

@test "dns-egress-blocked fails the wrong fix: a rule that allows all egress" {
  egress_stub
  POLICIES='default-deny-egress|["Egress"]|[{"ports":[{"port":8080}]},{}]' check dns-egress-blocked
  [ "$status" -ne 0 ]
  POLICIES="$(printf 'default-deny-egress|["Egress"]|[{"ports":[{"port":8080}]}]\nallow-all|["Egress"]|[{}]')" check dns-egress-blocked
  [ "$status" -ne 0 ]
}

@test "dns-egress-blocked fails the wrong fix: the upstream addressed by IP" {
  egress_stub
  UPSTREAM=http://10.43.207.135:8080/ check dns-egress-blocked
  [ "$status" -ne 0 ]
  [[ "$output" == *"no longer calls its upstream at http://echo-server"* ]] || false
}

@test "dns-egress-blocked fails the wrong fix: the upstream call switched off" {
  egress_stub
  UPSTREAM="" check dns-egress-blocked
  [ "$status" -ne 0 ]
  [[ "$output" == *'UPSTREAM_URL is ""'* ]] || false
}

@test "dns-egress-blocked passes a healthy lab with no record and no policy" {
  egress_stub
  RECORDED="" UPSTREAM="" POLICIES="" check dns-egress-blocked
  [ "$status" -eq 0 ]
}

@test "dns-egress-blocked fails with a reason when the policies cannot be listed" {
  egress_stub
  CLUSTER=down check dns-egress-blocked
  [ "$status" -ne 0 ]
  [[ "$output" == *"could not list the NetworkPolicies in shop"* ]] || false
}

@test "dns-egress-blocked fails with a reason when no pod is running" {
  egress_stub
  RUNNING="" check dns-egress-blocked
  [ "$status" -ne 0 ]
  [[ "$output" == *"no pod of shop/cart is running"* ]] || false
}

@test "dns-egress-blocked fails while the rollout has not completed, or scaled to zero, or gone" {
  egress_stub
  ROLLED_OUT=no READY=0 check dns-egress-blocked
  [[ "$output" == *"rollout of shop/cart has not completed"* ]] || false
  REPLICAS=0 check dns-egress-blocked
  [[ "$output" == *"scaled to 0 replicas"* ]] || false
  DEPLOY_EXISTS=no check dns-egress-blocked
  [ "$status" -ne 0 ]
  [[ "$output" == *"deployment shop/cart not found"* ]] || false
}

# ── webhook-cert-expired ──────────────────────────────────────────────────────

# COMPLIANT is what the API server says to a pod like the workload's own,
# NONCOMPLIANT to one without the label: admitted, refused (by the webhook) or
# other (refused by another admission check). HOOKS is "<name>|<failurePolicy>"
# per webhook in the configuration, empty when it is gone. Every dry-run
# request is kept in dry-run.json.
webhook_stub() {
  stub_script kubectl <<'STUB'
[ "${CLUSTER:-up}" = up ] || { echo "The connection to the server was refused" >&2; exit 1; }
case "$*" in
  *"get configmap labfault-webhook-cert-expired"*"data.webhook}"*) printf '%s' "${RECORDED-pod-policy}" ;;
  *"get configmap labfault-webhook-cert-expired"*"data.label}"*) printf 'app.kubernetes.io/name' ;;
  *"get deploy"*"serviceAccountName"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    printf 'pod-reporter:%s' "${RUNS_AS-pod-reporter}"
    ;;
  *"get deploy"*"jsonpath={.spec.replicas}"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    echo "${REPLICAS:-1}"
    ;;
  *"get deploy"*"jsonpath={.spec.template.spec}"*) printf '%s' '{"containers":[{"image":"cart:1.4","name":"cart"}]}' ;;
  *"get deploy"*"jsonpath={.spec.template.metadata.labels}"*) printf '%s' '{"app.kubernetes.io/name":"cart"}' ;;
  *"get validatingwebhookconfiguration pod-policy"*)
    hooks="${HOOKS-require-labels.pod-policy.svc|Fail}"
    [ -n "$hooks" ] || { echo 'Error from server (NotFound): validatingwebhookconfigurations "pod-policy" not found' >&2; exit 1; }
    printf '%s\n' "$hooks"
    ;;
  *"create --dry-run=server"*)
    pod="$(cat)"
    printf '%s\n' "$pod" >>"$STUB_DIR/dry-run.json"
    case "$pod" in
      *'"labels":{}'*) answer="${NONCOMPLIANT:-refused}" ;;
      *) answer="${COMPLIANT:-admitted}" ;;
    esac
    case "$answer" in
      admitted) echo "pod/admission-check-x7k2p created (server dry run)" ;;
      refused)
        case "$pod" in
          *'"labels":{}'*) echo 'Error from server (Forbidden): admission webhook "require-labels.pod-policy.svc" denied the request: pod has no app.kubernetes.io/name label; every pod here needs one' >&2 ;;
          *) echo 'Error from server (InternalError): Internal error occurred: failed calling webhook "require-labels.pod-policy.svc": failed to call webhook: Post "https://pod-policy-webhook.pod-policy.svc:443/validate?timeout=5s": tls: failed to verify certificate: x509: certificate has expired or is not yet valid' >&2 ;;
        esac
        exit 1
        ;;
      other)
        echo 'Error from server: admission webhook "validate.kyverno.svc-fail" denied the request: require-team-label' >&2
        exit 1
        ;;
    esac
    ;;
esac
STUB
}

@test "webhook-cert-expired passes when pods are admitted and the label rule still refuses one without the label" {
  webhook_stub
  check webhook-cert-expired
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "webhook-cert-expired tries pods built from the workload's own template, with and without its labels" {
  webhook_stub
  check webhook-cert-expired
  grep -q '"namespace":"shop","labels":{"app.kubernetes.io/name":"cart"}},"spec":{"containers":\[{"image":"cart:1.4"' "$STUB_DIR/dry-run.json"
  grep -q '"labels":{}},"spec":{"containers":\[{"image":"cart:1.4"' "$STUB_DIR/dry-run.json"
}

@test "webhook-cert-expired fails while the fault is in: a pod like the workload's own is refused" {
  webhook_stub
  COMPLIANT=refused check webhook-cert-expired
  [ "$status" -ne 0 ]
  [[ "$output" == *"a new pod of shop/cart is still refused"* ]] || false
  [[ "$output" == *"x509: certificate has expired"* ]] || false
}

@test "webhook-cert-expired fails the wrong fix: the webhook deleted" {
  webhook_stub
  HOOKS="" NONCOMPLIANT=admitted check webhook-cert-expired
  [ "$status" -ne 0 ]
  [[ "$output" == *"ValidatingWebhookConfiguration pod-policy is gone"* ]] || false
}

@test "webhook-cert-expired fails the wrong fix: failurePolicy Ignore, with or without a valid certificate" {
  webhook_stub
  HOOKS='require-labels.pod-policy.svc|Ignore' NONCOMPLIANT=admitted check webhook-cert-expired
  [ "$status" -ne 0 ]
  [[ "$output" == *"failurePolicy Ignore"* ]] || false
  HOOKS='require-labels.pod-policy.svc|Ignore' check webhook-cert-expired
  [ "$status" -ne 0 ]
  [[ "$output" == *"failurePolicy Ignore"* ]] || false
}

@test "webhook-cert-expired fails the wrong fix: the rule narrowed until it checks nothing in the namespace" {
  webhook_stub
  NONCOMPLIANT=admitted check webhook-cert-expired
  [ "$status" -ne 0 ]
  [[ "$output" == *"a pod without the app.kubernetes.io/name label is admitted in shop"* ]] || false
}

@test "webhook-cert-expired fails when the pod without the label is refused by another check, not the webhook" {
  webhook_stub
  NONCOMPLIANT=other check webhook-cert-expired
  [ "$status" -ne 0 ]
  [[ "$output" == *"but not by the webhook in pod-policy"* ]] || false
}

@test "webhook-cert-expired passes a healthy lab with no record and no webhook" {
  webhook_stub
  RECORDED="" HOOKS="" NONCOMPLIANT=admitted check webhook-cert-expired
  [ "$status" -eq 0 ]
}

@test "webhook-cert-expired fails with a reason when the cluster cannot answer, or the workload is gone or scaled to zero" {
  webhook_stub
  CLUSTER=down check webhook-cert-expired
  [ "$status" -ne 0 ]
  [[ "$output" == *"FAIL:"* ]] || false
  DEPLOY_EXISTS=no check webhook-cert-expired
  [ "$status" -ne 0 ]
  [[ "$output" == *"deployment shop/cart not found"* ]] || false
  REPLICAS=0 check webhook-cert-expired
  [ "$status" -ne 0 ]
  [[ "$output" == *"scaled to 0 replicas"* ]] || false
}

# ── tls-cert-renewal-failed ───────────────────────────────────────────────────

# tls_pki makes, once per file, the certificates the check reads, with real
# openssl: the lab CA; valid.crt (signed by it, 90 days); expired.crt (signed by
# it, ran out in 2024); fake.crt (self-signed, claims to be lab-ca, valid for
# ten years, the pasted-by-hand certificate).
tls_pki() {
  PKI="$BATS_FILE_TMPDIR/tls-pki"
  export PKI
  [ ! -f "$PKI/fake.crt" ] || return 0
  mkdir -p "$PKI"
  : >"$PKI/index.txt"
  echo 01 >"$PKI/serial"
  printf '%s\n' '[ req ]' 'distinguished_name = dn' 'prompt = no' '[ dn ]' 'CN = cart.lab.test' \
    '[ ca ]' 'default_ca = lab' '[ lab ]' "database = $PKI/index.txt" "new_certs_dir = $PKI" \
    "serial = $PKI/serial" 'default_md = sha256' 'policy = any' 'unique_subject = no' \
    '[ any ]' 'commonName = supplied' >"$PKI/openssl.cnf"
  openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj /CN=lab-ca \
    -keyout "$PKI/ca.key" -out "$PKI/ca.crt" >/dev/null 2>&1
  openssl req -new -newkey rsa:2048 -nodes -subj /CN=cart.lab.test \
    -keyout "$PKI/leaf.key" -out "$PKI/leaf.csr" >/dev/null 2>&1
  openssl x509 -req -in "$PKI/leaf.csr" -CA "$PKI/ca.crt" -CAkey "$PKI/ca.key" -CAcreateserial \
    -days 90 -out "$PKI/valid.crt" >/dev/null 2>&1
  openssl ca -batch -notext -config "$PKI/openssl.cnf" -cert "$PKI/ca.crt" -keyfile "$PKI/ca.key" \
    -in "$PKI/leaf.csr" -out "$PKI/expired.crt" -startdate 240101000000Z -enddate 240401000000Z >/dev/null 2>&1
  openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj /CN=lab-ca \
    -keyout "$PKI/fake.key" -out "$PKI/fake.crt" >/dev/null 2>&1
}

# SERVED names the certificate in the ingress's Secret (valid, expired or
# fake; empty for a Secret with none). INGRESS_TLS is "<secret>|<hosts>" for
# the ingress's tls section. CERTS is "<name>|<secret>|<Ready>|<issuer
# kind>|<issuer name>" for each Certificate. ISSUER_READY is the Ready status of
# the issuer the Certificate names; LAB_CA_SECRET is the key pair Secret of the
# working issuer, empty when the issuer is gone.
tls_stub() {
  tls_pki
  stub_script kubectl <<'STUB'
[ "${CLUSTER:-up}" = up ] || { echo "The connection to the server was refused" >&2; exit 1; }
cert_b64() { base64 <"$PKI/$1.crt" | tr -d '\n'; }
case "$*" in
  *"get ingress"*"rules[0].host"*) printf '%s' "${INGRESS_HOST-cart.lab.test}" ;;
  *"get ingress"*"spec.tls[*]"*)
    tls="${INGRESS_TLS-cart-tls-secret|cart.lab.test}"
    [ -z "$tls" ] || printf '%s\n' "$tls"
    ;;
  *"get clusterissuer lab-ca-issuer"*"spec.ca.secretName"*) printf '%s' "${LAB_CA_SECRET-lab-ca-secret}" ;;
  *"get secret lab-ca-secret"*) cert_b64 ca ;;
  *"get secret"*) [ -z "${SERVED-valid}" ] || cert_b64 "${SERVED-valid}" ;;
  *"get certificate"*"message"*) printf 'Issuing certificate as Secret does not exist' ;;
  *"get certificate"*) printf '%s\n' "${CERTS-cart-tls|cart-tls-secret|True|ClusterIssuer|lab-ca-issuer}" ;;
  *"get clusterissuer"*"Ready"*) printf '%s' "${ISSUER_READY-True}" ;;
  *"get issuer"*"Ready"*) printf '%s' "${ISSUER_READY-True}" ;;
esac
STUB
}

@test "tls-cert-renewal-failed passes when the ingress serves an unexpired lab CA certificate that a Ready Certificate renews" {
  tls_stub
  check tls-cert-renewal-failed
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [[ "$output" == *"OK: cart.lab.test is served with a lab CA certificate"* ]] || false
}

@test "tls-cert-renewal-failed passes when the learner gave the broken issuer its CA Secret, and when the Certificate uses a namespaced Issuer" {
  tls_stub
  CERTS='cart-tls|cart-tls-secret|True|ClusterIssuer|internal-ca-issuer' check tls-cert-renewal-failed
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  CERTS='cart-tls|cart-tls-secret|True|Issuer|lab-ca' check tls-cert-renewal-failed
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "tls-cert-renewal-failed passes when the learner renamed the Certificate and its Secret, as long as the ingress serves them" {
  tls_stub
  INGRESS_TLS='cart-cert|cart.lab.test' CERTS='renewed|cart-cert|True|ClusterIssuer|lab-ca-issuer' check tls-cert-renewal-failed
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "tls-cert-renewal-failed fails the untouched lab: the served certificate is expired and the Certificate is not Ready" {
  tls_stub
  SERVED=expired ISSUER_READY=False CERTS='cart-tls|cart-tls-secret|False|ClusterIssuer|internal-ca-issuer' check tls-cert-renewal-failed
  [ "$status" -ne 0 ]
  [[ "$output" == *"certificate served for cart.lab.test is expired"* ]] || false
  [[ "$output" == *"notAfter=Apr  1 00:00:00 2024"* ]] || false
}

@test "tls-cert-renewal-failed fails the wrong fix: a hand-made self-signed certificate with a long expiry in the Secret" {
  tls_stub
  SERVED=fake check tls-cert-renewal-failed
  [ "$status" -ne 0 ]
  [[ "$output" == *"was not signed by the lab CA"* ]] || false
  SERVED=fake CERTS='cart-tls|cart-tls-secret|False|ClusterIssuer|internal-ca-issuer' ISSUER_READY=False check tls-cert-renewal-failed
  [ "$status" -ne 0 ]
  [[ "$output" == *"was not signed by the lab CA"* ]] || false
}

@test "tls-cert-renewal-failed fails the wrong fix: the broken issuer given a new CA of its own, and says to use the lab CA's key pair" {
  tls_stub
  SERVED=fake CERTS='cart-tls|cart-tls-secret|True|ClusterIssuer|internal-ca-issuer' ISSUER_READY=True check tls-cert-renewal-failed
  [ "$status" -ne 0 ]
  [[ "$output" == *"was not signed by the lab CA"* ]] || false
  [[ "$output" == *"give the issuer the lab CA's key pair"* ]] || false
  [[ "$output" != *"not renewed by anything"* ]] || false
}

@test "tls-cert-renewal-failed fails the wrong fix: TLS removed from the ingress" {
  tls_stub
  INGRESS_TLS= check tls-cert-renewal-failed
  [ "$status" -ne 0 ]
  [[ "$output" == *"has no tls section"* ]] || false
  [[ "$output" == *"plain HTTP"* ]] || false
}

@test "tls-cert-renewal-failed fails when the ingress's tls section does not cover its host" {
  tls_stub
  INGRESS_TLS='cart-tls-secret|other.lab.test' check tls-cert-renewal-failed
  [ "$status" -ne 0 ]
  [[ "$output" == *"no tls entry of ingress shop/cart covers cart.lab.test"* ]] || false
}

@test "tls-cert-renewal-failed fails a valid lab CA certificate pasted into the Secret while the Certificate still cannot be issued" {
  tls_stub
  CERTS='cart-tls|cart-tls-secret|False|ClusterIssuer|internal-ca-issuer' ISSUER_READY=False check tls-cert-renewal-failed
  [ "$status" -ne 0 ]
  [[ "$output" == *"Certificate shop/cart-tls is not Ready"* ]] || false
  [[ "$output" == *"Secret does not exist"* ]] || false
}

@test "tls-cert-renewal-failed fails a Ready Certificate whose issuer still cannot sign, because the next renewal would fail" {
  tls_stub
  CERTS='cart-tls|cart-tls-secret|True|ClusterIssuer|internal-ca-issuer' ISSUER_READY=False check tls-cert-renewal-failed
  [ "$status" -ne 0 ]
  [[ "$output" == *"internal-ca-issuer, which is not Ready"* ]] || false
}

@test "tls-cert-renewal-failed fails when no Certificate manages the Secret the ingress serves" {
  tls_stub
  CERTS='other|other-secret|True|ClusterIssuer|lab-ca-issuer' check tls-cert-renewal-failed
  [ "$status" -ne 0 ]
  [[ "$output" == *"no Certificate in shop manages Secret cart-tls-secret"* ]] || false
  CERTS= check tls-cert-renewal-failed
  [ "$status" -ne 0 ]
  [[ "$output" == *"no Certificate in shop manages Secret cart-tls-secret"* ]] || false
}

@test "tls-cert-renewal-failed fails when the Secret was deleted and cert-manager cannot reissue it from the broken issuer" {
  tls_stub
  SERVED= ISSUER_READY=False CERTS='cart-tls|cart-tls-secret|False|ClusterIssuer|internal-ca-issuer' check tls-cert-renewal-failed
  [ "$status" -ne 0 ]
  [[ "$output" == *"has no certificate"* ]] || false
}

@test "tls-cert-renewal-failed fails with a reason when the Secret holds no certificate, the lab CA is gone or the cluster cannot answer" {
  tls_stub
  SERVED= check tls-cert-renewal-failed
  [ "$status" -ne 0 ]
  [[ "$output" == *"has no certificate"* ]] || false
  LAB_CA_SECRET= check tls-cert-renewal-failed
  [ "$status" -ne 0 ]
  [[ "$output" == *"could not read the lab CA"* ]] || false
  CLUSTER=down check tls-cert-renewal-failed
  [ "$status" -ne 0 ]
  [[ "$output" == *"could not read ingress shop/cart"* ]] || false
}

# ── rbac-forbidden-serviceaccount ─────────────────────────────────────────────

# ACCESS is what the pod-reporter's ServiceAccount may do: least (read the
# app's pods, list its services), none, readall (get, list and watch on every
# resource), wildverbs (every verb on pods and services), podsonly (pods but not
# services) or admin. GRANT_FOR is the identity the grants belong to; WIDE=yes
# grants them in every namespace; DEFAULT_CAN=yes lets ops' default account list
# pods too; RUNS_AS the reporter's serviceAccountName; CRB_ROLES the
# ClusterRoles bound to the reporter's account; LOG_LINE its latest log line.
rbac_stub() {
  stub_script kubectl <<'STUB'
[ "${CLUSTER:-up}" = up ] || { echo "The connection to the server was refused" >&2; exit 1; }
sa=system:serviceaccount:ops:pod-reporter
case "$*" in
  *"auth can-i"*)
    case "$*" in
      *"--as=system:serviceaccount:ops:default"*)
        [ "${DEFAULT_CAN:-no}" = yes ] && { echo yes; exit 0; } ;;
    esac
    case "$*" in
      *"--as=${GRANT_FOR:-$sa}"*) ;;
      *) echo no; exit 1 ;;
    esac
    case "$*" in
      *--all-namespaces*)
        [ "${ACCESS:-least}" = admin ] || [ "${WIDE:-no}" = yes ] || { echo no; exit 1; } ;;
    esac
    q="$(printf '%s' "$*" | sed -e 's/auth can-i //' -e 's/ -n [^ ]*//' -e 's/ --as=[^ ]*//' -e 's/ --all-namespaces//')"
    verb="${q%% *}"
    res="${q#* }"
    case "${ACCESS:-least}" in
      admin) echo yes ;;
      none) echo no; exit 1 ;;
      readall) case "$verb" in get | list | watch) echo yes ;; *) echo no; exit 1 ;; esac ;;
      wildverbs) case "$res" in pods | services) echo yes ;; *) echo no; exit 1 ;; esac ;;
      podsonly)
        case "$verb $res" in
          "get pods" | "list pods" | "watch pods") echo yes ;;
          *) echo no; exit 1 ;;
        esac
        ;;
      least)
        case "$verb $res" in
          "get pods" | "list pods" | "watch pods" | "list services") echo yes ;;
          *) echo no; exit 1 ;;
        esac
        ;;
    esac
    ;;
  *"get clusterrolebinding"*) printf '%s' "${CRB_ROLES-}" ;;
  *"rollout status"*) [ "${ROLLED_OUT:-yes}" = yes ] || exit 1 ;;
  *"get deploy"*"serviceAccountName"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    printf 'pod-reporter:%s' "${RUNS_AS-pod-reporter}"
    ;;
  *"get deploy"*"jsonpath={.spec.replicas}"*)
    [ "${DEPLOY_EXISTS:-yes}" = yes ] || exit 1
    echo "${REPLICAS:-1}"
    ;;
  *"logs deploy/pod-reporter"*) printf '%s' "${LOG_LINE-10:00:00 shop: 2 pods}" ;;
  *"get pods"*) echo "pod-reporter-abc   0/1   CrashLoopBackOff   5" ;;
esac
STUB
}

@test "rbac-forbidden-serviceaccount passes when the reporter has least privilege and is reporting" {
  rbac_stub
  check rbac-forbidden-serviceaccount
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "rbac-forbidden-serviceaccount asks as the reporter's own account, about the app's namespace" {
  rbac_stub
  check rbac-forbidden-serviceaccount
  assert_called kubectl "auth can-i list pods -n shop --as=system:serviceaccount:ops:pod-reporter"
}

@test "rbac-forbidden-serviceaccount fails while the fault is in, without naming the cause" {
  rbac_stub
  ACCESS=none check rbac-forbidden-serviceaccount
  [ "$status" -ne 0 ]
  [[ "$output" == *"pod reporter in ops is still not reporting on shop"* ]] || false
  [[ "$output" != *"serviceaccount"* ]] || false
  [[ "$output" != *"can-i"* ]] || false
}

@test "rbac-forbidden-serviceaccount names the missing grant once the reporter has some of its access" {
  rbac_stub
  ACCESS=podsonly check rbac-forbidden-serviceaccount
  [ "$status" -ne 0 ]
  [[ "$output" == *"system:serviceaccount:ops:pod-reporter cannot list services in shop"* ]] || false
  [[ "$output" == *"kubectl auth can-i --list -n shop --as=system:serviceaccount:ops:pod-reporter"* ]] || false
}

@test "rbac-forbidden-serviceaccount fails the wrong fix: the default account granted instead of the reporter's" {
  rbac_stub
  GRANT_FOR=system:serviceaccount:ops:default check rbac-forbidden-serviceaccount
  [ "$status" -ne 0 ]
  [[ "$output" == *"still not reporting on shop"* ]] || false
}

@test "rbac-forbidden-serviceaccount fails the wrong fix: cluster-admin bound to the default account" {
  rbac_stub
  GRANT_FOR=system:serviceaccount:ops:default ACCESS=admin check rbac-forbidden-serviceaccount
  [ "$status" -ne 0 ]
  [[ "$output" == *"still not reporting on shop"* ]] || false
}

@test "rbac-forbidden-serviceaccount fails the wrong fix: the reporter moved onto the default account" {
  rbac_stub
  for sa in default ""; do
    RUNS_AS="$sa" GRANT_FOR=system:serviceaccount:ops:default check rbac-forbidden-serviceaccount
    [ "$status" -ne 0 ] || { echo "runs as '$sa' passed"; return 1; }
    [[ "$output" == *"runs as the ServiceAccount default, not pod-reporter"* ]] || false
  done
}

@test "rbac-forbidden-serviceaccount fails the wrong fix: the reporter added to the binding with default left in" {
  rbac_stub
  DEFAULT_CAN=yes check rbac-forbidden-serviceaccount
  [ "$status" -ne 0 ]
  [[ "$output" == *"default ServiceAccount in ops can still list pods in shop"* ]] || false
}

@test "rbac-forbidden-serviceaccount fails the wrong fix: the reads granted in every namespace" {
  rbac_stub
  WIDE=yes check rbac-forbidden-serviceaccount
  [ "$status" -ne 0 ]
  [[ "$output" == *"can list pods in every namespace, not only shop"* ]] || false
  [[ "$output" == *"Least privilege is required"* ]] || false
}

@test "rbac-forbidden-serviceaccount fails the wrong fix: cluster-admin bound to the reporter" {
  rbac_stub
  ACCESS=admin CRB_ROLES=cluster-admin check rbac-forbidden-serviceaccount
  [ "$status" -ne 0 ]
  [[ "$output" == *"bound to the ClusterRole cluster-admin"* ]] || false
  [[ "$output" == *"Least privilege is required"* ]] || false
}

@test "rbac-forbidden-serviceaccount fails the wrong fix: admin or edit bound to the reporter" {
  rbac_stub
  for role in admin edit; do
    CRB_ROLES="$role" check rbac-forbidden-serviceaccount
    [ "$status" -ne 0 ] || { echo "$role passed"; return 1; }
    [[ "$output" == *"bound to the ClusterRole $role"* ]] || false
  done
}

@test "rbac-forbidden-serviceaccount fails the wrong fix: a wildcard resource rule, even read-only" {
  rbac_stub
  ACCESS=readall check rbac-forbidden-serviceaccount
  [ "$status" -ne 0 ]
  [[ "$output" == *"can also get secrets in shop"* ]] || false
  [[ "$output" == *"Least privilege is required"* ]] || false
}

@test "rbac-forbidden-serviceaccount fails the wrong fix: wildcard verbs on pods and services" {
  rbac_stub
  ACCESS=wildverbs check rbac-forbidden-serviceaccount
  [ "$status" -ne 0 ]
  [[ "$output" == *"can also delete pods in shop"* ]] || false
  [[ "$output" == *"Least privilege is required"* ]] || false
}

@test "rbac-forbidden-serviceaccount fails with the access in place while the reporter is not reporting" {
  rbac_stub
  LOG_LINE='Error from server (Forbidden): pods is forbidden' check rbac-forbidden-serviceaccount
  [ "$status" -ne 0 ]
  [[ "$output" == *"latest log line is not a report"* ]] || false
  LOG_LINE="" check rbac-forbidden-serviceaccount
  [ "$status" -ne 0 ]
  ROLLED_OUT=no check rbac-forbidden-serviceaccount
  [ "$status" -ne 0 ]
  [[ "$output" == *"rollout of ops/pod-reporter has not completed"* ]] || false
  [[ "$output" == *"rollout restart"* ]] || false
}

@test "rbac-forbidden-serviceaccount fails the wrong fix: the reporter scaled to zero or deleted" {
  rbac_stub
  REPLICAS=0 check rbac-forbidden-serviceaccount
  [ "$status" -ne 0 ]
  [[ "$output" == *"scaled to 0 replicas"* ]] || false
  DEPLOY_EXISTS=no check rbac-forbidden-serviceaccount
  [ "$status" -ne 0 ]
  [[ "$output" == *"deployment ops/pod-reporter not found"* ]] || false
}

@test "rbac-forbidden-serviceaccount fails with a reason when the cluster cannot answer" {
  rbac_stub
  CLUSTER=down check rbac-forbidden-serviceaccount
  [ "$status" -ne 0 ]
  [[ "$output" == *"FAIL:"* ]] || false
  [[ "$output" == *"Is the cluster reachable?"* ]] || false
}

@test "rbac-forbidden-serviceaccount fails with a reason when a permission query gets no answer" {
  stub_script kubectl <<'STUB'
case "$*" in
  *"auth can-i"*) echo "error: the server is unavailable" >&2; exit 1 ;;
esac
STUB
  check rbac-forbidden-serviceaccount
  [ "$status" -ne 0 ]
  [[ "$output" == *"did not answer whether"* ]] || false
}

@test "network-blackhole without an ingress passes through the service proxy" {
  policy_stub
  INGRESS_CLASS="" HTTP_CODE=000 check network-blackhole
  [ "$status" -eq 0 ]
  [[ "$output" == *"answers 200 through the API server's service proxy"* ]] || false
  grep -q "get --raw /api/v1/namespaces/shop/services/cart:8080/proxy/health" "$STUB_DIR/raw.calls"
}

@test "network-blackhole without an ingress fails while the deny-all policy is in" {
  policy_stub
  INGRESS_CLASS="" POLICIES='default-deny-ingress|["Ingress"]|' check network-blackhole
  [ "$status" -ne 0 ]
  [[ "$output" == *"admits no ingress traffic at all"* ]] || false
  [ ! -e "$STUB_DIR/raw.calls" ]
}

@test "network-blackhole without an ingress fails when the policy is gone but the proxy gets no answer" {
  policy_stub
  INGRESS_CLASS="" PROXY=down check network-blackhole
  [ "$status" -ne 0 ]
  [[ "$output" == *"service proxy for shop/cart (/health) returned 000"* ]] || false
  [[ "$output" == *"connection refused"* ]] || false
}

@test "network-blackhole with an ingress still asks the ingress, not the proxy" {
  policy_stub
  HTTP_CODE=502 PROXY=ok check network-blackhole
  [ "$status" -ne 0 ]
  [[ "$output" == *"http://cart.lab.test:8081/health returned 502"* ]] || false
  [ ! -e "$STUB_DIR/raw.calls" ]
}
