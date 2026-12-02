#!/usr/bin/env bash
# 27 补充复验（本机 Windows + Docker Desktop，仅作补充证据，不判 AC34 / AC01-33 全量通过）：
#   3.1 报警后轨迹点关联、3.2 司机历史（事件发生时关联司机）、3.3 权限矩阵全项。
# 独立 compose 项目 vms27c + 空命名卷；凭据在进程环境生成，不打印、不落盘。
set -euo pipefail
cd "C:/Users/YuanS/Documents/paper/ja/vehicle-monitoring-system"

D=.scratch/vehicle-monitoring/evidence
LOGS=$D/logs
API_LOG=$D/27-supplement-api.log
SQL_LOG=$D/27-supplement-sql.log
CHECK_LOG=$D/27-supplement-checks.log
TMPB=$LOGS/27-supp-body.tmp
mkdir -p "$LOGS"
: > "$API_LOG"; : > "$SQL_LOG"; : > "$CHECK_LOG"

say() { echo "$*" | tee -a "$API_LOG"; }
chk() { local label=$1 expected=$2 actual=$3
  if [ "$expected" = "$actual" ]; then echo "PASS  $label  expected=$expected actual=$actual" | tee -a "$CHECK_LOG"
  else echo "FAIL  $label  expected=$expected actual=$actual" | tee -a "$CHECK_LOG"; fi; }
chk_not() { local label=$1 forbidden=$2 actual=$3
  if [ "$actual" != "$forbidden" ]; then echo "PASS  $label  actual=$actual (not $forbidden)" | tee -a "$CHECK_LOG"
  else echo "FAIL  $label  actual=$actual" | tee -a "$CHECK_LOG"; fi; }
gen() { python -c 'import secrets;print("".join(secrets.choice("abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789") for _ in range(28)))'; }
urlenc() { python -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1],safe=""))' "$1"; }

export COMPOSE_PROJECT_NAME=vms27c
export VMS_DB_USERNAME=vms
export VMS_DB_PASSWORD=$(gen)
export MYSQL_ROOT_PASSWORD=$(gen)
export VMS_BOOTSTRAP_ADMIN_USERNAME=vms27cadmin
export VMS_BOOTSTRAP_ADMIN_PASSWORD=$(gen)
export WEB_PORT=18094 VMS_SERVER_PORT=18095 VMS_TCP_PORT=19003
export VMS_SUBNET=172.31.0.0/24 VMS_WEB_IP=172.31.0.10 VMS_TRUSTED_PROXIES=172.31.0.10/32
export VMS_GIT_COMMIT=$(git rev-parse --short HEAD)
API=http://127.0.0.1:18095/api/v1

req() {
  local m=$1 p=$2 t=$3 data=${4:-}
  if [ -n "$data" ]; then
    CODE=$(curl -s -o "$TMPB" -w '%{http_code}' -X "$m" "$API$p" -H "satoken: $t" -H 'Content-Type: application/json' -d "$data")
  else
    CODE=$(curl -s -o "$TMPB" -w '%{http_code}' -X "$m" "$API$p" -H "satoken: $t")
  fi
  BODY=$(cat "$TMPB")
  case "$CODE" in 200|201|204) ;; *) say "  $m $p -> $CODE body=$BODY" ;; esac
}
req_file() {
  local p=$1 t=$2 out=$3
  CODE=$(curl -s -o "$out" -w '%{http_code}' "$API$p" -H "satoken: $t")
  BODY="(binary $out)"
}
login() {
  curl -s -X POST "$API/auth/login" -H 'Content-Type: application/json' \
    -d "{\"username\":\"$1\",\"password\":\"$2\"}"
}
token_of() { python -c 'import sys,json;print(json.load(sys.stdin).get("token",""))'; }
role_of() { python -c 'import sys,json;print(json.load(sys.stdin).get("roleCode",""))'; }
sql() { docker exec -e MYSQL_PWD="$MYSQL_ROOT_PASSWORD" vms27c-mysql-1 mysql -uroot -N -e "USE vms; $1" | tee -a "$SQL_LOG"; }

say "=== 27 supplement deploy $(date -u +%FT%TZ) commit=$VMS_GIT_COMMIT ==="
docker compose build 2>&1 | tail -20 | tee -a "$API_LOG"
docker compose up -d 2>&1 | tail -10 | tee -a "$API_LOG"
for i in $(seq 1 90); do
  st=$(docker inspect -f '{{.State.Health.Status}}' vms27c-web-1 2>/dev/null || echo none)
  [ "$st" = healthy ] && { say "all healthy at check $i"; break; }
  sleep 5
done
docker compose ps | tee -a "$API_LOG"
docker logs vms27c-server-1 2>&1 | grep -E "Current version|Successfully applied|Started Vehicle" | tail -6 | tee -a "$API_LOG"

say "=== seed first ==="
docker compose run --rm server seed 2>&1 | grep -E "演示档案 seed 完成|ERROR|Exception" | tee -a "$API_LOG" || true
say "=== seed second ==="
docker compose run --rm server seed 2>&1 | grep -E "演示档案 seed 完成|ERROR|Exception" | tee -a "$API_LOG" || true

say "=== wait 125s so backfill window starts after binding effective_from ==="
sleep 125
say "=== simulator $(date -u +%FT%TZ) ==="
sed 's/^port=9000$/port=19003/' simulator/scenarios/demo-seed.conf > "$LOGS/27-supp-demo.conf"
C:/Java/jdk-21.0.9/bin/java.exe -cp "simulator/target/classes;protocol/target/classes" \
  com.vms.simulator.ScenarioSimulator --config "$LOGS/27-supp-demo.conf" \
  --output-dir "$LOGS/27-supp-demo-run" 2>&1 | tail -8 | tee -a "$API_LOG"

ADMIN_JSON=$(login "$VMS_BOOTSTRAP_ADMIN_USERNAME" "$VMS_BOOTSTRAP_ADMIN_PASSWORD")
AT=$(echo "$ADMIN_JSON" | token_of)
[ -n "$AT" ] || { say "admin login failed"; exit 1; }
say "admin login ok role=$(echo "$ADMIN_JSON" | role_of)"

req GET /fleets "$AT"
FLEET_A=$(echo "$BODY" | python -c 'import sys,json;print([f["id"] for f in json.load(sys.stdin) if f["fleetCode"]=="DEMO-FLEET"][0])')
say "fleet DEMO-FLEET=$FLEET_A"
req GET /vehicles "$AT"
VEH_A=$(echo "$BODY" | python -c 'import sys,json;print([v["id"] for v in json.load(sys.stdin) if v["plateNo"]=="DEMO-A001"][0])')
say "vehicle DEMO-A001=$VEH_A"

say ""
say "=== 3.1 报警后轨迹点关联 ==="
req GET /alarms "$AT"
echo "$BODY" > "$LOGS/27-supp-alarms.json"
echo "$BODY" | python -c 'import sys,json;r=json.load(sys.stdin);print("alarms",len(r),[(x["id"],x["alarmType"],x["conditionState"],x["plateNo"]) for x in r])' | tee -a "$API_LOG"
ALARM_ID=$(echo "$BODY" | python -c 'import sys,json;r=[x for x in json.load(sys.stdin) if x["alarmType"]=="OVERSPEED" and x["vehicleId"]=='"$VEH_A"'];print(r[0]["id"] if r else "")')
[ -n "$ALARM_ID" ] || { say "no OVERSPEED alarm, stop"; exit 1; }
say "overspeed alarm id=$ALARM_ID"
req GET "/alarms/$ALARM_ID" "$AT"
echo "$BODY" > "$LOGS/27-supp-alarm-detail.json"
echo "$BODY" | python -c 'import sys,json;d=json.load(sys.stdin);print("detail",d["id"],d["alarmType"],d["conditionState"],"driver=",d.get("driver"),"position=",d.get("position"),"start=",d["startTime"])' | tee -a "$API_LOG"
START=$(echo "$BODY" | python -c 'import sys,json;print(json.load(sys.stdin)["startTime"])')
VEH_ALARM=$(echo "$BODY" | python -c 'import sys,json;print(json.load(sys.stdin)["vehicleId"])')
read -r FROM TO < <(python -c 'import sys,datetime as dt;t=dt.datetime.fromisoformat(sys.argv[1]);print((t-dt.timedelta(minutes=5)).isoformat(),(t+dt.timedelta(minutes=5)).isoformat())' "$START")
FROM=${FROM%$'\r'}; TO=${TO%$'\r'}
req GET "/tracks?vehicleId=$VEH_ALARM&from=$(urlenc "$FROM")&to=$(urlenc "$TO")" "$AT"
echo "$BODY" > "$LOGS/27-supp-tracks.json"
echo "$BODY" | python -c 'import sys,json;d=json.load(sys.stdin);print("tracks raw=",d["rawPointCount"],"display=",d["displayPointCount"],"segments=",len(d["segments"]))' | tee -a "$API_LOG"
python - "$LOGS/27-supp-alarm-detail.json" "$LOGS/27-supp-tracks.json" <<'PY' | tee -a "$CHECK_LOG" || true
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8")); t=json.load(open(sys.argv[2],encoding="utf-8"))
pos=d.get("position")
if not pos:
    print("FAIL  alarm detail position missing"); sys.exit(0)
gps=pos["gpsTime"]
pts=[p for s in t["segments"] for p in s["points"]]
hit=[p for p in pts if p["gpsTime"]==gps]
if not hit:
    print(f"FAIL  alarm position {gps} not among track display points"); sys.exit(0)
p=hit[0]
ok=abs(p["lng"]-pos["lng"])<1e-6 and abs(p["lat"]-pos["lat"])<1e-6 and abs(p["speedKph"]-pos["speedKph"])<0.1
print(("PASS" if ok else "FAIL")+f"  alarm position {gps} matches track point lng={p['lng']} lat={p['lat']} speed={p['speedKph']}")
PY
sql "SELECT 'alarm',id,vehicle_id,driver_id,start_time FROM alarm WHERE id=$ALARM_ID;"
sql "SELECT 'track',gps_time,lng,lat,speed FROM track_point WHERE vehicle_id=$VEH_ALARM AND gps_time BETWEEN (SELECT start_time FROM alarm WHERE id=$ALARM_ID) - INTERVAL 5 MINUTE AND (SELECT start_time FROM alarm WHERE id=$ALARM_ID) + INTERVAL 5 MINUTE ORDER BY gps_time LIMIT 50;"

say ""
say "=== 3.2 司机历史（事件发生时关联司机） ==="
req GET "/vehicles/$VEH_A/driver" "$AT"
echo "$BODY" | tee -a "$API_LOG"
DRIVER_A=$(echo "$BODY" | python -c 'import sys,json;print(json.load(sys.stdin)["driverId"])')
chk "alarm driver snapshot is seeded driver $DRIVER_A" "$DRIVER_A" "$(python -c 'import sys,json;print(json.load(open(sys.argv[1],encoding="utf-8")).get("driverId"))' "$LOGS/27-supp-alarm-detail.json")"
req POST /drivers "$AT" "{\"driverNo\":\"SUPP-DX01\",\"name\":\"Supp Driver X\",\"phone\":\"13900000009\",\"fleetId\":$FLEET_A}"
DRIVER_X=$(echo "$BODY" | python -c 'import sys,json;print(json.load(sys.stdin)["id"])')
say "created driver X id=$DRIVER_X"
req PUT "/vehicles/$VEH_A/driver" "$AT" "{\"driverId\":$DRIVER_X}"
echo "$BODY" | tee -a "$API_LOG"
req GET "/alarms/$ALARM_ID" "$AT"
echo "$BODY" > "$LOGS/27-supp-alarm-detail-after-rebind.json"
AFTER=$(echo "$BODY" | python -c 'import sys,json;d=json.load(sys.stdin);print(d.get("driverId"))')
chk "alarm driver snapshot unchanged after rebind" "$DRIVER_A" "$AFTER"
req GET "/vehicles/$VEH_A/driver-bindings" "$AT"
echo "$BODY" | python -c 'import sys,json;print("vehicle bindings",[(b["driverId"],b["effectiveFrom"],b["effectiveTo"]) for b in json.load(sys.stdin)])' | tee -a "$API_LOG"
req GET "/drivers/$DRIVER_A/vehicle-bindings" "$AT"
echo "$BODY" | python -c 'import sys,json;print("driver $DRIVER_A bindings",[(b["vehicleId"],b["effectiveFrom"],b["effectiveTo"]) for b in json.load(sys.stdin)])' | tee -a "$API_LOG"
sql "SELECT id,driver_id,vehicle_id,effective_from,effective_to FROM vehicle_driver_binding WHERE vehicle_id=$VEH_A ORDER BY effective_from,id;"

say ""
say "=== 3.3 权限矩阵 ==="
req POST /fleets "$AT" '{"fleetCode":"SUPP-B","fleetName":"Supp Fleet B"}'
FLEET_B=$(echo "$BODY" | python -c 'import sys,json;print(json.load(sys.stdin)["id"])')
req POST /vehicles "$AT" "{\"plateNo\":\"SUPP-B001\",\"fleetId\":$FLEET_B}"
VEH_B=$(echo "$BODY" | python -c 'import sys,json;print(json.load(sys.stdin)["id"])')
say "fleet B=$FLEET_B vehicle B001=$VEH_B"

MON_PW=$(gen)
LEAD_PW=$(gen)
req POST /users "$AT" "{\"username\":\"supp-monitor\",\"password\":\"$MON_PW\",\"roleCode\":\"MONITOR\",\"fleetIds\":[]}"
req POST /users "$AT" "{\"username\":\"supp-leader\",\"password\":\"$LEAD_PW\",\"roleCode\":\"FLEET_LEADER\",\"fleetIds\":[$FLEET_A]}"
MON_JSON=$(login supp-monitor "$MON_PW")
MT=$(echo "$MON_JSON" | token_of)
LEAD_JSON=$(login supp-leader "$LEAD_PW")
LT=$(echo "$LEAD_JSON" | token_of)
say "monitor login role=$(echo "$MON_JSON" | role_of) leader login role=$(echo "$LEAD_JSON" | role_of)"
[ -n "$MT" ] && [ -n "$LT" ] || { say "role login failed"; exit 1; }

# 数据范围
req GET /vehicles "$AT"; A_N=$(echo "$BODY" | python -c 'import sys,json;print(len(json.load(sys.stdin)))')
req GET /vehicles "$MT"; M_N=$(echo "$BODY" | python -c 'import sys,json;print(len(json.load(sys.stdin)))')
req GET /vehicles "$LT"; L_N=$(echo "$BODY" | python -c 'import sys,json;print(len(json.load(sys.stdin)))')
say "vehicle counts admin=$A_N monitor=$M_N leader=$L_N"
chk "monitor sees whole enterprise" "$A_N" "$M_N"
chk_not "leader does not see fleet B vehicle count" "$A_N" "$L_N"
echo "$BODY" | python -c 'import sys,json;rows=json.load(sys.stdin);print("leader plates",[r["plateNo"] for r in rows]);assert all(r["fleetId"]!='"$FLEET_B"' for r in rows);print("PASS  leader vehicle list has no fleet B rows")' | tee -a "$CHECK_LOG" || true

req GET "/vehicles?fleetId=$FLEET_B" "$LT"; chk "leader explicit fleetId=B rejected" 403 "$CODE"
req GET "/vehicles/$VEH_B" "$LT"; chk "leader cross-fleet vehicle detail rejected" 403 "$CODE"
req GET "/statistics/overview?fleetId=$FLEET_B" "$LT"; chk "leader cross-fleet statistics rejected" 403 "$CODE"
req GET "/statistics/overview?fleetId=$FLEET_B" "$MT"; chk "monitor cross-fleet statistics allowed" 200 "$CODE"
req GET /alarms "$LT"; chk "leader alarm list allowed" 200 "$CODE"
echo "$BODY" | python -c 'import sys,json;rows=json.load(sys.stdin);print("leader alarm fleets",sorted({r["fleetId"] for r in rows}));assert all(r["fleetId"]!='"$FLEET_B"' for r in rows);print("PASS  leader alarm list has no fleet B rows")' | tee -a "$CHECK_LOG" || true

# 处置与指令
req POST "/alarms/$ALARM_ID/handle" "$LT" '{"targetStatus":"PROCESSING","remark":"supp"}'
chk "leader alarm handle rejected" 403 "$CODE"
req POST "/alarms/$ALARM_ID/handle" "$MT" '{"targetStatus":"PROCESSING","remark":"supp"}'
chk "monitor alarm handle allowed" 200 "$CODE"

req GET /terminals "$AT"
T_A=$(echo "$BODY" | python -c 'import sys,json;print([t["id"] for t in json.load(sys.stdin) if t["terminalNo"]=="99000000000000000001"][0])')
req POST /commands/text "$LT" "{\"terminalId\":$T_A,\"text\":\"supp\",\"textType\":0}"
chk "leader command dispatch rejected" 403 "$CODE"
req POST /commands/text "$MT" "{\"terminalId\":$T_A,\"text\":\"supp\",\"textType\":0}"
chk_not "monitor command dispatch not permission-denied" 403 "$CODE"

req POST /geofences "$LT" "{\"fenceName\":\"SUPP-A\",\"fenceType\":\"CIRCLE\",\"centerLng\":116.397,\"centerLat\":39.908,\"radiusM\":500,\"enterEnabled\":true,\"leaveEnabled\":true,\"vehicleIds\":[$VEH_A]}"
chk "leader geofence create rejected" 403 "$CODE"
req POST /geofences "$MT" "{\"fenceName\":\"SUPP-A\",\"fenceType\":\"CIRCLE\",\"centerLng\":116.397,\"centerLat\":39.908,\"radiusM\":500,\"enterEnabled\":true,\"leaveEnabled\":true,\"vehicleIds\":[$VEH_A]}"
chk "monitor geofence create allowed" 201 "$CODE"

# 管理员专属
req GET /admin/alarm-rules "$MT"; chk "monitor alarm rules rejected" 403 "$CODE"
req GET /users "$MT"; chk "monitor account admin rejected" 403 "$CODE"
req GET /audit/logs "$MT"; chk "monitor audit rejected" 403 "$CODE"
req GET /admin/track-retention "$MT"; chk "monitor track retention rejected" 403 "$CODE"
req POST /outbox/999999/redeliver "$MT"; chk "monitor outbox redeliver rejected" 403 "$CODE"

# 导出
req_file "/reports/exports/vehicles.xlsx?fleetId=$FLEET_B" "$LT" "$LOGS/27-supp-export-leader-cross.xlsx"
chk "leader cross-fleet export rejected" 403 "$CODE"
req_file "/reports/exports/vehicles.xlsx" "$LT" "$LOGS/27-supp-export-leader.xlsx"
chk "leader own-fleet export allowed" 200 "$CODE"
python - "$LOGS/27-supp-export-leader.xlsx" <<'PY' | tee -a "$CHECK_LOG" || true
import sys,zipfile
z=zipfile.ZipFile(sys.argv[1])
blob=b"".join(z.read(n) for n in z.namelist() if n.endswith(".xml"))
leak=b"SUPP-B001" in blob
print(("FAIL" if leak else "PASS")+"  leader export contains no fleet B plate")
PY
req_file "/reports/exports/vehicles.xlsx" "$MT" "$LOGS/27-supp-export-monitor.xlsx"
chk "monitor export allowed" 200 "$CODE"

# WS ticket 签发（订阅过滤由 BrowserFlowTest 覆盖）
req POST /auth/ws-ticket "$LT" '{}'
chk_not "leader ws ticket not rejected" 403 "$CODE"

say ""
say "=== summarize $(date -u +%FT%TZ) ==="
{ grep -c '^PASS' "$CHECK_LOG" || true; } | sed 's/^/PASS=/' | tee -a "$API_LOG"
{ grep -c '^FAIL' "$CHECK_LOG" || true; } | sed 's/^/FAIL=/' | tee -a "$API_LOG"
