#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
#
# The codespace's postAttachCommand. The first time someone attaches after
# setup.sh, it prints the brief of the incident setup.sh left running:
# labctl start again keeps the lab and does not inject twice. Later attaches
# print nothing, so a fixed incident is never started again by itself.
set -eu

marker="$HOME/.snowops/welcome-pending"
[ -f "$marker" ] || exit 0
rm -f "$marker"
labctl start
