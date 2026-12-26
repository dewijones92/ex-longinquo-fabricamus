#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
  echo "usage: totum-audio <YouTube link> [file]" >&2
  exit 2
fi
link='^https?://([a-z]+\.)?(youtube\.com|youtu\.be)/(.*[?&]v=|shorts/|live/|embed/)?([A-Za-z0-9_-]{11})([?&#/].*)?$'
if [[ "$1" =~ ^[A-Za-z0-9_-]{11}$ ]]; then
  id=$1
elif [[ "$1" =~ $link ]]; then
  id=${BASH_REMATCH[4]}
else
  echo "❌ That is not a link to one YouTube video: $1" >&2
  exit 2
fi

if [ "$#" -eq 2 ] && [ -d "$2" ]; then
  echo "❌ That is a folder, not a file: $2" >&2
  exit 2
fi

folder=$(dirname "${2:-$PWD/x}")
part=$(mktemp "$folder/.totum-audio.XXXXXX")
trap 'rm -f "$part"' EXIT
worker=$(base64 -w0 "$here/totum-audio-worker.py")
echo "⏳ Asking Totum on the Pi for the sound of $id" >&2
"$here/on-pi.sh" "echo $worker | base64 -d | docker exec -i totum-fetch python3 - $id" >"$part"
if [ ! -s "$part" ]; then
  echo "❌ Totum sent an empty file" >&2
  exit 1
fi

if [ "$#" -eq 2 ]; then
  target=$2
elif [ "$(head -c 4 "$part" | od -An -tx1 | tr -d ' \n')" = 1a45dfa3 ]; then
  if head -c 64 "$part" | grep -aq webm; then target=$PWD/$id.webm; else target=$PWD/$id.mka; fi
else
  target=$PWD/$id.m4a
fi
chmod 644 "$part"
mv -T "$part" "$target"
echo "✅ $(stat -c %s "$target") bytes" >&2
printf '%s\n' "$target"
