#!/usr/bin/env bash
set -euo pipefail
source=${REVIEW_RULES_REPO:-https://github.com/dewijones92/semel-scriptum-ubique-valet}
rules=$HOME/.cache/ex-longinquo/pull-request-rules

mkdir -p "$(dirname "$rules")"
{
  flock 9
  if [ ! -d "$rules/.git" ]; then
    git clone --quiet --depth 1 "$source" "$rules"
  fi
  git -C "$rules" fetch --quiet --depth 1 "$source" main
  git -C "$rules" reset --quiet --hard FETCH_HEAD
} 9>"$rules.lock"

export PHONE_QUIET_SECONDS=1000000
exec node "$rules/review/main.mjs" "$@"
