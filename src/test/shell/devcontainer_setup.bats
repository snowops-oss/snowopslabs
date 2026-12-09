#!/usr/bin/env bats
# SPDX-License-Identifier: Apache-2.0
#
# .devcontainer/setup.sh is a codespace's first run: it puts labctl on PATH
# from a release on stable, from source on main, then runs labctl start and
# leaves a marker for welcome.sh. welcome.sh (each attach) and ui.sh (each
# start) are tested at the end. Every command they call is a stub that logs
# its name.

setup() {
  ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../../.." && pwd)"
  WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/snowops-devcontainer.XXXXXX")" && pwd)"
  LOG="$WORK/calls"
  export LOG
  unset SNOWOPS_VERSION

  CLONE="$WORK/lab"
  mkdir -p "$CLONE/.devcontainer" "$CLONE/config" "$WORK/bin"
  cp "$ROOT/.devcontainer/setup.sh" "$ROOT/.devcontainer/welcome.sh" "$ROOT/.devcontainer/ui.sh" "$CLONE/.devcontainer/"
  HOME="$WORK/home"
  export HOME
  mkdir -p "$HOME"
  echo "PROFILE=k3d" >"$CLONE/config/.env.example"
  stub "$CLONE/install.sh" install.sh
  for cmd in make labctl docker timeout; do stub "$WORK/bin/$cmd" "$cmd"; done
  export PATH="$WORK/bin:$PATH"
}

teardown() {
  rm -rf "$WORK"
}

# stub <path> <name> writes a command that logs its name and arguments.
stub() {
  printf '#!/bin/sh\necho "%s $*" >>"$LOG"\n' "$2" >"$1"
  chmod +x "$1"
}

@test "a release checkout installs the released labctl, then starts a first incident" {
  echo "1.8.0" >"$CLONE/LAB_VERSION"
  run sh "$CLONE/.devcontainer/setup.sh"
  [ "$status" -eq 0 ]
  grep -q '^install.sh' "$LOG"
  ! grep -q '^make' "$LOG"
  [ "$(tail -n 1 "$LOG")" = "labctl start" ]
  [ -f "$HOME/.snowops/welcome-pending" ]
}

@test "main builds labctl from source and creates .env, then starts a first incident" {
  echo "1.8.0-dev" >"$CLONE/LAB_VERSION"
  run sh "$CLONE/.devcontainer/setup.sh"
  [ "$status" -eq 0 ]
  grep -qxF "make -C $CLONE cli-install" "$LOG"
  ! grep -q '^install.sh' "$LOG"
  [ "$(cat "$CLONE/.env")" = "PROFILE=k3d" ]
  [ "$(tail -n 1 "$LOG")" = "labctl start" ]
}

@test "main keeps an existing .env" {
  echo "1.8.0-dev" >"$CLONE/LAB_VERSION"
  echo "PROFILE=kind" >"$CLONE/.env"
  run sh "$CLONE/.devcontainer/setup.sh"
  [ "$status" -eq 0 ]
  [ "$(cat "$CLONE/.env")" = "PROFILE=kind" ]
}

@test "SNOWOPS_VERSION installs that release even on main" {
  echo "1.8.0-dev" >"$CLONE/LAB_VERSION"
  SNOWOPS_VERSION=9.9.9 run sh "$CLONE/.devcontainer/setup.sh"
  [ "$status" -eq 0 ]
  grep -q '^install.sh' "$LOG"
  ! grep -q '^make' "$LOG"
}

@test "a failed source build stops before labctl start" {
  echo "1.8.0-dev" >"$CLONE/LAB_VERSION"
  printf '#!/bin/sh\necho "make $*" >>"$LOG"\nexit 2\n' >"$WORK/bin/make"
  run sh "$CLONE/.devcontainer/setup.sh"
  [ "$status" -ne 0 ]
  ! grep -q '^labctl' "$LOG"
  [ ! -f "$HOME/.snowops/welcome-pending" ]
}

@test "a failed labctl start leaves no welcome marker" {
  echo "1.8.0" >"$CLONE/LAB_VERSION"
  printf '#!/bin/sh\necho "labctl $*" >>"$LOG"\nexit 1\n' >"$WORK/bin/labctl"
  run sh "$CLONE/.devcontainer/setup.sh"
  [ "$status" -ne 0 ]
  [ ! -f "$HOME/.snowops/welcome-pending" ]
}

@test "the first attach after setup shows the brief once" {
  mkdir -p "$HOME/.snowops"
  : >"$HOME/.snowops/welcome-pending"
  run sh "$CLONE/.devcontainer/welcome.sh"
  [ "$status" -eq 0 ]
  [ "$(cat "$LOG")" = "labctl start" ]
  [ ! -f "$HOME/.snowops/welcome-pending" ]
  run sh "$CLONE/.devcontainer/welcome.sh"
  [ "$status" -eq 0 ]
  [ "$(cat "$LOG")" = "labctl start" ]
}

@test "an attach with no marker starts nothing" {
  run sh "$CLONE/.devcontainer/welcome.sh"
  [ "$status" -eq 0 ]
  [ ! -f "$LOG" ]
}

@test "each start serves the dashboard in the background" {
  run sh "$CLONE/.devcontainer/ui.sh"
  [ "$status" -eq 0 ]
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    grep -qxF "labctl ui" "$LOG" 2>/dev/null && break
    sleep 0.2
  done
  grep -qxF "labctl ui" "$LOG"
}
