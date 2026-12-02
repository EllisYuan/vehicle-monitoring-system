#!/usr/bin/env bash
# 22 补验环境初始化：登录 → 车队/3 车/3 终端 → 绑定 → 多边形围栏。
# 凭据从本地 vms-desktop-local server 容器的环境变量读取，不打印、不落盘。
set -euo pipefail
BASE=http://127.0.0.1:18095
ENVDUMP=$(docker inspect vms-desktop-local-server-1 --format '{{range .Config.Env}}{{println .}}{{end}}')
ADM=$(printf '%s\n' "$ENVDUMP" | grep '^VMS_BOOTSTRAP_ADMIN_USERNAME=' | cut -d= -f2-)
ADP=$(printf '%s\n' "$ENVDUMP" | grep '^VMS_BOOTSTRAP_ADMIN_PASSWORD=' | cut -d= -f2-)
BODY=$(python -c 'import json,sys; print(json.dumps({"username":sys.argv[1],"password":sys.argv[2]}))' "$ADM" "$ADP")
LOGIN=$(curl -sS -X POST "$BASE/api/v1/auth/login" -H 'Content-Type: application/json' --data-binary "$BODY")
TOKEN=$(python -c 'import json,sys; print(json.load(sys.stdin)["token"])' <<<"$LOGIN")
jget() { python -c 'import json,sys; print(json.load(sys.stdin)[sys.argv[1]])' "$1"; }
api() { curl -sS -H "satoken: $TOKEN" -H 'Content-Type: application/json' "$@"; }
FLEET=$(api -X POST "$BASE/api/v1/fleets" --data-binary '{"fleetCode":"T22","fleetName":"22验收车队"}')
FLEET_ID=$(jget id <<<"$FLEET")
VIDS=(); TIDS=()
for i in 21 22 23; do
  V=$(api -X POST "$BASE/api/v1/vehicles" --data-binary "{\"plateNo\":\"验收A$i\",\"fleetId\":$FLEET_ID}")
  VID=$(jget id <<<"$V")
  T=$(api -X POST "$BASE/api/v1/terminals" --data-binary "{\"terminalNo\":\"013800220000000000$i\"}")
  TID=$(jget id <<<"$T")
  api -X PUT "$BASE/api/v1/vehicles/$VID/terminal" --data-binary "{\"terminalId\":$TID}" >/dev/null
  VIDS+=("$VID"); TIDS+=("$TID")
  echo "vehicle $VID terminal $TID"
done
GF=$(api -X POST "$BASE/api/v1/geofences" --data-binary "{\"fenceName\":\"22验收围栏\",\"fenceType\":\"POLYGON\",\"vertices\":[{\"lng\":116.3995,\"lat\":39.905},{\"lng\":116.4065,\"lat\":39.905},{\"lng\":116.4065,\"lat\":39.911},{\"lng\":116.3995,\"lat\":39.911}],\"enterEnabled\":true,\"leaveEnabled\":true,\"vehicleIds\":[${VIDS[0]},${VIDS[1]},${VIDS[2]}]}")
GFID=$(jget id <<<"$GF")
GFSTATUS=$(jget status <<<"$GF")
echo "fleet $FLEET_ID geofence $GFID status $GFSTATUS"
python - "$FLEET_ID" "${VIDS[*]}" "${TIDS[*]}" "$GFID" "$GFSTATUS" <<'PY'
import json,sys
out={"fleetId":int(sys.argv[1]),"vehicleIds":[int(x) for x in sys.argv[2].split()],
     "terminalIds":[int(x) for x in sys.argv[3].split()],"geofenceId":int(sys.argv[4]),
     "geofenceStatus":sys.argv[5]}
open('.scratch/vehicle-monitoring/evidence/logs/22-rerun/resources.json','w').write(json.dumps(out,ensure_ascii=False,indent=2))
print("resources.json written")
PY
