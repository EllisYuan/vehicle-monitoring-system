#!/usr/bin/env bash
# 单场景 commands：模拟器保持监听期间由管理 API 下发文本与临时跟踪指令并核对应答。
set -euo pipefail
D=.scratch/vehicle-monitoring/evidence/logs/22-rerun
BASE=http://127.0.0.1:18095
ENVDUMP=$(docker inspect vms-desktop-local-server-1 --format '{{range .Config.Env}}{{println .}}{{end}}')
ADM=$(printf '%s\n' "$ENVDUMP" | grep '^VMS_BOOTSTRAP_ADMIN_USERNAME=' | cut -d= -f2-)
ADP=$(printf '%s\n' "$ENVDUMP" | grep '^VMS_BOOTSTRAP_ADMIN_PASSWORD=' | cut -d= -f2-)
BODY=$(python -c 'import json,sys; print(json.dumps({"username":sys.argv[1],"password":sys.argv[2]}))' "$ADM" "$ADP")
TOKEN=$(curl -sS -X POST "$BASE/api/v1/auth/login" -H 'Content-Type: application/json' --data-binary "$BODY" | python -c 'import json,sys; print(json.load(sys.stdin)["token"])')
api() { curl -sS -H "satoken: $TOKEN" -H 'Content-Type: application/json' "$@"; }
J=C:/Java/jdk-21.0.9/bin/java.exe
"$J" -cp "simulator/target/classes;protocol/target/classes" com.vms.simulator.ScenarioSimulator \
  --config "$D/22-commands-only.conf" --output-dir "$D/run5" > "$D/run5-cli.log" 2>&1 &
PID=$!
sleep 6
for TID in 1 2 3; do
  api -X POST "$BASE/api/v1/commands/text" --data-binary "{\"terminalId\":$TID,\"text\":\"22验收文本指令-$TID\",\"textType\":1}" >/dev/null
  api -X POST "$BASE/api/v1/commands/tracking" --data-binary "{\"terminalId\":$TID,\"intervalSeconds\":10,\"validSeconds\":60}" >/dev/null
  echo "dispatched text+tracking to terminal $TID"
done
wait $PID
echo "run5_exit=$?"
