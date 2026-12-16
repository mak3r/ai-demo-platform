#!/usr/bin/env bash
source "$(dirname "$0")/../lib/common.sh"
load_config
case "$TARGET" in aws) exec "$PLATFORM_DIR/scripts/aws-up.sh";; laptop) exec "$PLATFORM_DIR/scripts/laptop-up.sh";; esac
