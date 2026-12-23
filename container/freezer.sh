#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$here/settings.sh"

export XDG_CACHE_HOME=$FREEZER_CACHE_HOME
export CLAUDE_USAGE_MONITOR_PAUSE_PERCENT=98
export CLAUDE_USAGE_MONITOR_PAUSE_WHEN_BLIND=1
export CLAUDE_TOOLS_LOG_LEVEL=info

exec node "$FREEZER_DIR/claude-usage-monitor.ts" "$@"
