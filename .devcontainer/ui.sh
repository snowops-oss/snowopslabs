#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
#
# The codespace's postStartCommand: serve the dashboard in the background on
# port 3939, which Codespaces forwards and opens in a browser tab. It keeps
# running after this script returns; its output goes to ~/.snowops/ui.log.
set -eu

mkdir -p "$HOME/.snowops"
nohup labctl ui >"$HOME/.snowops/ui.log" 2>&1 &
