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
# ===== Strix setup (first run builds the venv here, ~2 min) =====
if [ ! -x "$BASE/strixenv/bin/python" ]; then
  echo "building strix venv..."
  export UV_INSTALL_DIR="$BASE/.uvbin" UV_PYTHON_INSTALL_DIR="$BASE/.uvpy" UV_CACHE_DIR="$BASE/.uvcache"
  [ -x "$BASE/.uvbin/uv" ] || curl -LsSf https://astral.sh/uv/install.sh | sh >/dev/null 2>&1
  "$BASE/.uvbin/uv" venv "$BASE/strixenv" --python 3.12 >/dev/null 2>&1
  "$BASE/.uvbin/uv" pip install --python "$BASE/strixenv/bin/python" strix-agent >/dev/null 2>&1
  SP=$(ls "$BASE"/strixenv/lib/python*/site-packages/strix/skills/__init__.py 2>/dev/null | head -1)
  [ -n "$SP" ] && sed -i 's/max_skills=5/max_skills=50/' "$SP"
  rm -rf "$BASE/.uvcache" 2>/dev/null
  echo "strix venv done"
fi
sed -i 's|/tmp/strixenv|'"$BASE"'/strixenv|g' "$BASE/strix-local/strix_scan.sh" 2>/dev/null
mkdir -p "$BASE/pool"
K=$(grep -o "nvapi-[A-Za-z0-9_\\-]*" "$BASE/artex-local/evolution.env" 2>/dev/null | head -1)
[ -n "$K" ] && printf 'NVIDIA_API_KEY=%s\n' "$K" > "$BASE/pool/add_pool_keys.sh"
pkill -f "strix view" 2>/dev/null; pkill -f strix_api.py 2>/dev/null
cd "$BASE/strix-local" 2>/dev/null && {
  setsid nohup "$BASE/strixenv/bin/strix" view --host 0.0.0.0 --port 8090 --no-open > viewer.log 2>&1 < /dev/null &
  setsid nohup python3 "$BASE/strix-local/strix_api.py" > api.log 2>&1 < /dev/null &
  sleep 3
  VT=$(grep -o "token=[A-Za-z0-9_-]*" viewer.log 2>/dev/null | head -1 | cut -d= -f2)
  SID=$(hostname)
  VURL="https://8090-$SID.proxy.daytona.works"
  [ -n "$VT" ] && VURL="$VURL/?token=$VT"
  echo "$VURL" > "$BASE/hackdash/strix_view_url"
  echo "STRIX_UP viewer=$VURL"
}
SKT="$HOME/pcstorage/strix-skills-artex.tgz"
if [ -f "$SKT" ]; then rm -rf "$BASE/strix-skills-artex"; tar xzf "$SKT" -C "$BASE/" 2>/dev/null
else mkdir -p "$BASE/strix-skills-artex"; fi
# ===== end strix =====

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
