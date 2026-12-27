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
  cat > "$BASE/strix-local/strix_patches.py" <<'PATCH_EOF'
#!/usr/bin/env python3
"""Apply Mohamed's strix updates to a fresh strix-agent install (idempotent)."""
import pathlib, shutil
import strix

root = pathlib.Path(strix.__file__).parent

# 1. skills/__init__.py: cap 5 -> 50 + 500KB byte budget
p = root / "skills" / "__init__.py"
src = p.read_text()
if "500_000" not in src:
    shutil.copy2(p, str(p) + ".bak_fo")
    a = "max_skills: int | None = 5"
    assert src.count(a) == 1, "cap anchor missing"
    src = src.replace(a, "max_skills: int | None = 50")
    a = 'f"got {len(skill_list)}. Aim for 1-3 related skills per specialist."'
    assert src.count(a) == 1, "cap msg anchor missing"
    src = src.replace(a, 'f"got {len(skill_list)}. Aim for 3-8 related skills per specialist."')
    a = "    return None\n\n\n_LOADED_SKILLS"
    assert src.count(a) == 1, "return anchor missing"
    budget = (
        "    total = 0\n"
        "    for name in skill_list:\n"
        "        for _f in _candidate_skill_files(name):\n"
        "            try:\n"
        "                total += _f.stat().st_size\n"
        "            except OSError:\n"
        "                pass\n"
        "    if total > 500_000:\n"
        "        return (\n"
        '            f"Requested skills total {total // 1024}KB, over the 500KB budget per agent "\n'
        '            f"(bundles vary in size: artex ~10KB, dsh ~72KB, repo ~127KB). Pick fewer or "\n'
        '            f"smaller bundles for this agent, or load more on demand via the load_skill tool."\n'
        "        )\n"
        "    return None\n"
        "\n"
        "\n"
        "_LOADED_SKILLS"
    )
    src = src.replace(a, budget)
    p.write_text(src)
    print("skills/__init__.py patched")
else:
    print("skills/__init__.py already patched")

# 2. tools/agents_graph/tools.py: docstring rewrite (3-8 aim, cap 50, routing)
p2 = root / "tools" / "agents_graph" / "tools.py"
src2 = p2.read_text()
if "Skill routing cheat-sheet" not in src2:
    shutil.copy2(p2, str(p2) + ".bak_fo")
    a = "Aim for **1-3 related skills** per agent. Up to 5 only when the"
    assert src2.count(a) == 1, "docstring aim anchor missing"
    src2 = src2.replace(a, "Aim for **3-8 related skills** per agent. Up to 20 is fine when the")
    a = "One skill = most focused (e.g., XSS-only). Five skills = upper"
    assert src2.count(a) == 1, "docstring upper anchor missing"
    src2 = src2.replace(a, "One skill = most focused (e.g., XSS-only). Fifty is the")
    n = src2.count("Max 5; prefer 1-3.")
    assert n == 1, f"args anchor count {n}"
    src2 = src2.replace("Max 5; prefer 1-3.", "Max 50; prefer 3-8.")
    a = "    **When to spawn vs do it yourself:**"
    cnt = src2.count(a)
    assert cnt == 1, f"spawn anchor count {cnt}"
    cheat = (
        "    **Skill routing cheat-sheet:**\n"
        "\n"
        "    - Web/API targets: ``artex/api-security`` + ``artex/api-recon`` plus\n"
        "      the matching ``dsh/*_bundle`` and ``repo/hunt_bundle*`` skills.\n"
        "    - Binaries: ``artex/ghidra``.\n"
        "    - Source audits: ``artex/codeaudit`` + ``custom/impact_escalation``.\n"
        "    - Bundles vary in size (artex ~10KB, dsh ~72KB, repo ~127KB); the\n"
        "      loader enforces a 500KB budget per agent, so prefer fewer,\n"
        "      targeted bundles and load more on demand.\n"
        "\n"
        "    **When to spawn vs do it yourself:**"
    )
    src2 = src2.replace(a, cheat, 1)
    p2.write_text(src2)
    print("tools.py patched")
else:
    print("tools.py already patched")
PATCH_EOF
  "$BASE/strixenv/bin/python" "$BASE/strix-local/strix_patches.py" 2>&1 | tail -2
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
APPLIED=0
SFULL="$HOME/pcstorage/strixfull.tgz"
if [ -f "$SFULL" ]; then
  rm -rf /tmp/sfull; mkdir -p /tmp/sfull
  if tar xzf "$SFULL" -C /tmp/sfull 2>/dev/null; then
    rm -rf "$BASE/strix-skills-artex"; cp -r /tmp/sfull/strix-skills-artex "$BASE/" 2>/dev/null
    SPK=$(ls -d /tmp/sfull/strixenv/lib/python*/site-packages/strix 2>/dev/null | head -1)
    DST=$(ls -d "$BASE"/strixenv/lib/python*/site-packages/strix 2>/dev/null | head -1)
    if [ -n "$SPK" ] && [ -n "$DST" ]; then
      cp "$SPK/skills/__init__.py" "$DST/skills/__init__.py" 2>/dev/null
      cp "$SPK/tools/agents_graph/tools.py" "$DST/tools/agents_graph/tools.py" 2>/dev/null
      cp -r "$SPK/tools/mcp/." "$DST/tools/mcp/" 2>/dev/null
    fi
    grep -q "None = 5)" "$DST/skills/__init__.py" 2>/dev/null || APPLIED=1
  fi
  rm -rf /tmp/sfull
fi
if [ "$APPLIED" != "1" ]; then
  P2=$(ls "$BASE"/strix-local/strix_patches.py 2>/dev/null)
  [ -n "$P2" ] && "$BASE/strixenv/bin/python" "$P2" 2>&1 | tail -2
fi
# ===== end strix =====

# ===== ARTEX full (app + tools + artex2 DB) =====
AP="$BASE/artex-local"
AH="http://127.0.0.1:8787/api/health"
PGU=artex; PGP=artex123
AOK=$(curl -s -m 3 "$AH" 2>/dev/null | grep -c '"ok"')
ADB=0
if [ -f "$AP/pgdata/PG_VERSION" ]; then
  "$AP/pg/bin/pg_ctl" -D "$AP/pgdata" status >/dev/null 2>&1 || "$AP/pg/bin/pg_ctl" -D "$AP/pgdata" -o "-c unix_socket_directories=$AP" -l "$AP/pgdata/pg.log" -w start >/dev/null 2>&1
  PGPASSWORD=$PGP "$AP/pg/bin/psql" -h 127.0.0.1 -U $PGU -d artex2 -tAc "SELECT 1" 2>/dev/null | grep -q 1 && ADB=1
fi
if [ "$AOK" != "1" ] && [ "$ADB" != "1" ]; then
  B="$HOME/pcstorage"
  if [ ! -f "$AP/artex.mine" ]; then
    if [ ! -s "$B/artexfull.tgz" ] && [ -s "$B/artexfull_00.part" ] && [ -s "$B/artexfull_01.part" ]; then
      cat "$B/artexfull_00.part" "$B/artexfull_01.part" > "$B/artexfull.tgz"
    fi
    if [ "$(stat -c%s "$B/artexfull.tgz" 2>/dev/null)" = "562259394" ]; then
      if tar xzf "$B/artexfull.tgz" -C "$BASE/" 2>/dev/null; then
        rm -f "$B/artexfull_00.part" "$B/artexfull_01.part"
        echo "artex files extracted"
      fi
    fi
  fi
  if [ ! -f "$AP/artex.mine" ]; then echo "ARTTEX_MISSING: artexfull parts not found in pcstorage"; fi
  if [ ! -f "$AP/pgdata/PG_VERSION" ] && [ -x "$AP/pg/bin/initdb" ]; then
    [ -d "$AP/pgdata" ] && rm -rf "$AP/pgdata"
    "$AP/pg/bin/initdb" -D "$AP/pgdata" --locale=C -U $PGU > "$AP/pgdata_init.log" 2>&1
  fi
  if [ -f "$AP/pgdata/PG_VERSION" ]; then
    "$AP/pg/bin/pg_ctl" -D "$AP/pgdata" status >/dev/null 2>&1 || "$AP/pg/bin/pg_ctl" -D "$AP/pgdata" -o "-c unix_socket_directories=$AP" -l "$AP/pgdata/pg.log" -w start >/dev/null 2>&1
    PGPASSWORD=$PGP "$AP/pg/bin/psql" -h 127.0.0.1 -U $PGU -d postgres -c "CREATE USER $PGU SUPERUSER PASSWORD '$PGP'" >/dev/null 2>&1
    PGPASSWORD=$PGP "$AP/pg/bin/psql" -h 127.0.0.1 -U $PGU -d postgres -c "ALTER USER $PGU WITH PASSWORD '$PGP'" >/dev/null 2>&1
    PGPASSWORD=$PGP "$AP/pg/bin/psql" -h 127.0.0.1 -U $PGU -d postgres -c "DROP DATABASE IF EXISTS artex2 WITH (FORCE)" >/dev/null 2>&1
    PGPASSWORD=$PGP "$AP/pg/bin/psql" -h 127.0.0.1 -U $PGU -d postgres -c "CREATE DATABASE artex2 OWNER $PGU" >/dev/null 2>&1
    if [ -s "$B/artex2.dump" ]; then
      echo "restoring artex2 DB (takes a few minutes)..."
      PGPASSWORD=$PGP "$AP/pg/bin/pg_restore" -h 127.0.0.1 -U $PGU -d artex2 --no-owner --role=$PGU "$B/artex2.dump" 2>&1 | tail -3
    fi
    ADB=1
  fi
fi
K=$(ls "$BASE/hackdash/nv_keys"/key_*.txt 2>/dev/null | head -1)
if [ -n "$K" ] && [ -d "$AP" ]; then
  CUR=$(cat "$K")
  if ! grep -q "$CUR" "$AP/evolution.env" 2>/dev/null; then
    grep -v "^NVIDIA_API_KEY=" "$AP/evolution.env" 2>/dev/null > /tmp/ee_tmp
    printf "NVIDIA_API_KEY=%s\n" "$CUR" >> /tmp/ee_tmp
    mv /tmp/ee_tmp "$AP/evolution.env"
  fi
fi
if [ "$AOK" != "1" ] && [ -f "$AP/artex.mine" ]; then
  pkill -f "artex.mine" 2>/dev/null
  cd "$AP"
  set -a; [ -f "$AP/evolution.env" ] && . "$AP/evolution.env"; set +a
  export GOMEMLIMIT=2500MiB ARTEX_SANDBOX=off ARTEX_ALLOW_UNISOLATED=1
  setsid nohup ./artex.mine -addr 0.0.0.0:8787 -data "$AP/run" > "$AP/artex_run.log" 2>&1 < /dev/null &
  sleep 8
  ACODE=$(curl -s -o /dev/null -w "%{http_code}" "$AH" 2>/dev/null)
  echo "ARTTEX_UP port=8787 http=$ACODE"
  [ "$ACODE" != "200" ] && tail -5 "$AP/artex_run.log" 2>/dev/null
  echo "افتح لينك Preview للبورت 8787 من اللوحة، تسجيل الدخول ARTEX / 12345678"
fi
# ===== end ARTEX =====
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
