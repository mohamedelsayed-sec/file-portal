#!/bin/bash
# Setup hackdash project on this sandbox - by Fo (wajo.ai)
set -u
SRC="$HOME/pcstorage/proj.tar.gz"
if [ ! -f "$SRC" ]; then echo "NO_TARBALL: $SRC"; exit 1; fi
BASE=/workspace
if ! (mkdir -p "$BASE" 2>/dev/null && touch "$BASE/.wtest" 2>/dev/null && rm -f "$BASE/.wtest"); then
  BASE="$HOME/pwroot"; mkdir -p "$BASE"
fi
if [ ! -f "$BASE/hackdash/dash.py" ]; then
  echo "extracting..."
  tar xzf "$SRC" -C "$BASE"
else
  echo "already extracted, starting..."
fi
mkdir -p "$BASE/artex-local" "$BASE/hackdash/bprof" "$BASE/hackdash/runs" "$BASE/hackdash/nv_keys" "$BASE/hackdash/wordlists"
if [ ! -s "$BASE/artex-local/evolution.env" ]; then
  K=$(ls "$BASE/hackdash/nv_keys"/key_*.txt 2>/dev/null | head -1)
  [ -n "$K" ] && printf "NVIDIA_API_KEY=%s\n" "$(cat "$K")" > "$BASE/artex-local/evolution.env"
fi
[ -f "$BASE/hackdash/strix_view_url" ] || : > "$BASE/hackdash/strix_view_url"
[ -f "$BASE/hackdash/dev.log" ] || : > "$BASE/hackdash/dev.log"
sed -i 's/^PORT=8095/PORT=8001/' "$BASE/hackdash/dash.py"
sed -i 's/("127.0.0.1",PORT)/("0.0.0.0",PORT)/' "$BASE/hackdash/dash.py"
if [ "$BASE" != "/workspace" ]; then
  sed -i "s|/workspace/|$BASE/|g" "$BASE/hackdash/dash.py"
  find "$BASE/artex-tools/hvenv/bin" -maxdepth 1 -type f -exec sed -i "s|/workspace/|$BASE/|g" {} \; 2>/dev/null
  sed -i "s|/workspace/|$BASE/|g" "$BASE/artex-tools/hvenv/pyvenv.cfg" 2>/dev/null
fi
pkill -f "python3 dash.py" 2>/dev/null
cd "$BASE/hackdash"
setsid nohup python3 dash.py > dash_run.log 2>&1 < /dev/null &
if [ -f "$HOME/file_portal/token.txt" ]; then
  T=$(cat "$HOME/file_portal/token.txt")
  pkill -f "python3 portal.py" 2>/dev/null
  cd "$HOME/file_portal" && setsid nohup env PORTAL_TOKEN="$T" PORTAL_PORT=8000 python3 portal.py > portal.log 2>&1 < /dev/null &
fi
sleep 3
CODE=$(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:8001/ 2>/dev/null)
echo "DASH_UP port=8001 http=$CODE"
tail -3 "$BASE/hackdash/dash_run.log" 2>/dev/null
echo "افتح لينك Preview للبورت 8001 من اللوحة، والمخزن على 8000 كالعادة"
