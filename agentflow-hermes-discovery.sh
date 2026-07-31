#!/bin/bash
# agentflow-hermes-discovery
# Makes hermes-user Claude sessions visible in the AgentFlow dashboard.
# On every run it (1) reinstalls the patched cross-user hook.js into the hermes
# home and (2) writes a discovery file pointing at the LIVE ingest port that the
# root-owned AgentFlow app currently listens on (the app picks a fresh ephemeral
# port each start). Invoked by agent-flow.service ExecStartPost; idempotent and
# safe to re-run by hand. Self-healing: restores hook + discovery if wiped.
set -u

DISCOVERY_DIR=/root/.claude/agent-flow
HERMES_DIR=/home/hermes/.claude/agent-flow
CANON_HOOK=/usr/local/share/agentflow/hermes-hook.js
WORKSPACE=/home/hermes

# (1) (re)install the patched cross-user hook.js for hermes
mkdir -p "$HERMES_DIR"
if [ -f "$CANON_HOOK" ]; then
  cp -f "$CANON_HOOK" "$HERMES_DIR/hook.js"
fi

# (2) find the LIVE root-owned discovery file and mirror its port for hermes
live=""; LIVE_PID=""; LIVE_PORT=""
for f in "$DISCOVERY_DIR"/*.json; do
  [ -e "$f" ] || continue
  case "$(basename "$f")" in workspaces.json|hermes-discovery.json) continue ;; esac
  pid=$(python3 -c "import json;print(json.load(open('$f'))['pid'])" 2>/dev/null) || continue
  port=$(python3 -c "import json;print(json.load(open('$f'))['port'])" 2>/dev/null) || continue
  if kill -0 "$pid" 2>/dev/null; then
    live="$f"; LIVE_PID="$pid"; LIVE_PORT="$port"
    break
  else
    rm -f "$f"   # prune stale/dead-PID discovery file left by a prior run
  fi
done

if [ -z "$live" ]; then
  echo "agentflow-hermes-discovery: no LIVE AgentFlow discovery file in $DISCOVERY_DIR" >&2
  chown -R hermes:hermes "$HERMES_DIR" 2>/dev/null || true
  exit 1
fi

printf '{"port":%s,"pid":%s,"workspace":"%s"}\n' \
  "$LIVE_PORT" "$LIVE_PID" "$WORKSPACE" > "$HERMES_DIR/hermes-discovery.json"
chown -R hermes:hermes "$HERMES_DIR"
echo "agentflow-hermes-discovery: hook reinstalled; wrote port=$LIVE_PORT pid=$LIVE_PID workspace=$WORKSPACE"
