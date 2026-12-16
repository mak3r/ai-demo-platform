#!/usr/bin/env bash
# ssh to the target host (AWS server node or the laptop). Extra args are run remotely.
source "$(dirname "$0")/../lib/common.sh"
load_config
[[ "$TARGET" == aws ]] && tofu_init
target_ssh "$@"
