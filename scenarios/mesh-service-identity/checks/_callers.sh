#!/bin/sh
# Shared by the mesh-service-identity check scripts; source it, do not run it.

# fail prints each argument on its own line to stderr and exits 1.
fail() {
  echo "FAIL: $1" >&2
  shift
  for line in "$@"; do
    echo "      $line" >&2
  done
  exit 1
}

# call <namespace> <caller> <method> <path> prints the HTTP code payments
# answers with, 000 when the connection is refused or closed. It stops when
# there is no pod to call from, because then nothing was tested.
call() {
  _code=$(kubectl -n "$1" exec "deploy/$2" -c app -- curl -s -m 5 -o /dev/null -w '%{http_code}' \
    -X "$3" "http://payments.id-shop:8080$4" 2>/dev/null </dev/null) || true
  [ -n "$_code" ] || fail "no request could be sent from $2 in $1, so nothing was tested." \
    "Look: kubectl -n $1 get pods -l app=$2"
  printf '%s' "$_code"
}

# want <namespace> <caller> <method> <path> <code> <hint> compares one answer.
want() {
  _got=$(call "$1" "$2" "$3" "$4") || exit 1
  [ "$_got" != "$5" ] || return 0
  if [ "$5" = 403 ] && [ "$_got" = 200 ]; then
    fail "$2: $3 $4 got $_got, want $5." "$6" \
      "Applied it just now? Check again in a minute: a connection that was open keeps the old rules for up to 45 seconds."
  fi
  fail "$2: $3 $4 got $_got, want $5." "$6"
}
