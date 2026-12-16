#!/usr/bin/env bash
source "$(dirname "$0")/../lib/common.sh"
load_config
case "$TARGET" in aws) exec "$PLATFORM_DIR/scripts/aws-down.sh";; laptop) exec "$PLATFORM_DIR/scripts/laptop-down.sh";; esac
