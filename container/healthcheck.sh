#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$here/settings.sh"

if ! age=$(tick_age); then
  echo "unhealthy: no freezer tick has finished"
  exit 1
fi
if [ "$age" -ge "$FREEZER_MAX_TICK_AGE_SECONDS" ]; then
  echo "unhealthy: the last freezer tick finished ${age}s ago, the limit is ${FREEZER_MAX_TICK_AGE_SECONDS}s"
  exit 1
fi
if ! curl --fail --silent --show-error --max-time 10 --output /dev/null "http://127.0.0.1:${T3_PORT}/"; then
  echo "unhealthy: T3 did not answer on port ${T3_PORT}"
  exit 1
fi
echo "healthy: T3 answers on port ${T3_PORT}, last freezer tick ${age}s ago"
