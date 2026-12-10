#!/usr/bin/env bash
# Shared helpers for probing a workload's /health from a detection check.
#
# Sourced, not executed:
#   . "$(cd "$(dirname "$0")/../../_lib" && pwd)/probe.sh"

# ingress_present - succeed when the cluster has an ingress controller. A
# controller registers an IngressClass when it installs, so one API read
# answers without DNS or a route to the controller. A cluster that cannot
# answer reads as having none, and the probe then fails on its own.
ingress_present() {
  [ -n "$(kubectl get ingressclass -o name 2>/dev/null || true)" ]
}

# service_proxy_get <namespace> <service> <path> - print the body of an HTTP GET
# on the Service's first port, asked through the API server's service proxy.
# It fails unless the Service has a ready endpoint that answers 2xx, and needs
# nothing installed in the cluster beyond the Service itself.
service_proxy_get() {
  local port
  port="$(kubectl -n "$1" get svc "$2" -o 'jsonpath={.spec.ports[0].port}' 2>/dev/null || true)"
  if [ -z "$port" ]; then
    echo "Service $1/$2 not found, or it has no port" >&2
    return 1
  fi
  kubectl get --raw "/api/v1/namespaces/$1/services/$2:$port/proxy$3"
}
