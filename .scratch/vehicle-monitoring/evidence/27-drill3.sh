#!/usr/bin/env bash
# 27 Phase B 补充演练（外网可用版，vms27d 独立项目）：
#   0 空卷部署 + seed + 模拟器 → 1 备份 → 2 真实升级（重建镜像，git.commit 变化）
#   → 3 回滚到旧镜像 → 4 空库恢复备份 → 5 Redis 重启 → 6 清理。
# 本机 Windows + Docker Desktop，仅作补充证据，不判 AC34。
set -uo pipefail
cd "C:/Users/YuanS/Documents/paper/ja/vehicle-monitoring-system"
export COMPOSE_PROJECT_NAME=vms27d
D=.scratch/vehicle-monitoring/evidence
LOGS=$D/logs
OUT=$D/27-drill3.log
: > "$OUT"
say() { echo "$*" | tee -a "$OUT"; }
chk() { if [ "$2" = "$3" ]; then echo "PASS  $1 expected=$2 actual=$3" | tee -a "$OUT"
        else echo "FAIL  $1 expected=$2 actual=$3" | tee -a "$OUT"; fi; }
gen() { python -c 'import secrets;print("".join(secrets.choice("abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789") for _ in range(28)))' | tr -d '\r'; }

export VMS_DB_USERNAME=vms VMS_DB_PASSWORD=$(gen) MYSQL_ROOT_PASSWORD=$(gen)
export VMS_BOOTSTRAP_ADMIN_USERNAME=vms27dadmin VMS_BOOTSTRAP_ADMIN_PASSWORD=$(gen)
export WEB_PORT=18096 VMS_SERVER_PORT=18097 VMS_TCP_PORT=19004
export VMS_SUBNET=172.32.0.0/24 VMS_WEB_IP=172.32.0.10 VMS_TRUSTED_PROXIES=172.32.0.10/32
export VMS_GIT_COMMIT="$(git rev-parse --short HEAD)"

q() { docker exec -e MYSQL_PWD="$MYSQL_ROOT_PASSWORD" vms27d-mysql-1 mysql -uroot -N -e "USE vms; $1"; }
counts() { q "SELECT CONCAT('fleet=',(SELECT COUNT(*) FROM fleet),',vehicle=',(SELECT COUNT(*) FROM vehicle),',terminal=',(SELECT COUNT(*) FROM terminal),',driver=',(SELECT COUNT(*) FROM driver),',track=',(SELECT COUNT(*) FROM track_point),',alarm=',(SELECT COUNT(*) FROM alarm),',audit=',(SELECT COUNT(*) FROM audit_log));"; }
ver() { docker compose run --rm --no-deps server version 2>>"$OUT" | grep -E "application.version|build.time|git.commit" | tr '\n' ' '; }
login_ok() {
  curl -s -X POST "http://127.0.0.1:18097/api/v1/auth/login" -H 'Content-Type: application/json' \
    -d "{\"username\":\"$VMS_BOOTSTRAP_ADMIN_USERNAME\",\"password\":\"$VMS_BOOTSTRAP_ADMIN_PASSWORD\"}" \
    | python -c 'import sys,json;print("yes" if json.load(sys.stdin).get("token") else "no")' | tr -d '\r'
}
wait_healthy() { for i in $(seq 1 90); do st=$(docker inspect -f '{{.State.Health.Status}}' vms27d-web-1 2>/dev/null || echo none); [ "$st" = healthy ] && return 0; sleep 5; done; return 1; }

say "=== 27 drill3 start $(date -u +%FT%TZ) ==="
say "docker $(docker info --format '{{.ServerVersion}}') compose $(docker compose version --short)"
say "network repo.maven.apache.org=$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 https://repo.maven.apache.org/maven2/ || true)"

say ""
say "=== 0. 空卷部署 + seed + 模拟器（基线） ==="
docker compose build 2>&1 | tail -6 | tee -a "$OUT"
docker compose up -d 2>&1 | tail -4 | tee -a "$OUT"
wait_healthy && say "healthy after first deploy" || say "FAIL healthy after first deploy"
docker logs vms27d-server-1 2>&1 | grep -E "Current version|Successfully applied" | tail -2 | tee -a "$OUT"
docker compose run --rm server seed 2>&1 | grep -E "演示档案 seed 完成" | tee -a "$OUT"
sleep 130
sed 's/^port=9000$/port=19004/' simulator/scenarios/demo-seed.conf > "$LOGS/27-drill3-demo.conf"
C:/Java/jdk-21.0.9/bin/java.exe -cp "simulator/target/classes;protocol/target/classes" \
  com.vms.simulator.ScenarioSimulator --config "$LOGS/27-drill3-demo.conf" \
  --output-dir "$LOGS/27-drill3-demo-run" 2>&1 | grep -E "^run:|^terminal:" | tee -a "$OUT"
BASE_COUNTS=$(counts); say "baseline counts: $BASE_COUNTS"
BASE_VER=$(ver); say "baseline version: $BASE_VER"
BASE_IMG=$(docker inspect vms27d-server-1 --format '{{.Image}}'); say "baseline server image: ${BASE_IMG#sha256:}"
docker tag vms27d-server vms27d-server:prev; docker tag vms27d-web vms27d-web:prev
say "tagged baseline images as :prev"
chk "baseline track rows present" yes "$(q 'SELECT IF(COUNT(*)>0,"yes","no") FROM track_point;')"

say ""
say "=== 1. 备份（mysqldump --single-transaction） ==="
BK=$LOGS/27-drill3-backup.sql
docker exec -e MYSQL_PWD="$MYSQL_ROOT_PASSWORD" vms27d-mysql-1 \
  mysqldump -uroot --single-transaction --routines --triggers --events \
  --set-gtid-purged=OFF --databases vms > "$BK"
say "backup size=$(wc -c < "$BK") sha256=$(sha256sum "$BK" | cut -d' ' -f1)"
say "backup CREATE TABLE count=$(grep -c '^CREATE TABLE' "$BK")"

say ""
say "=== 2. 真实升级：重建镜像（git.commit 带 -drill）并保留数据卷重建容器 ==="
export VMS_GIT_COMMIT="$(git rev-parse --short HEAD)-drill"
docker compose build server web 2>&1 | tail -8 | tee -a "$OUT"
docker compose up -d --force-recreate server web 2>&1 | tail -4 | tee -a "$OUT"
wait_healthy && say "healthy after upgrade" || say "FAIL healthy after upgrade"
UP_VER=$(ver); say "after upgrade version: $UP_VER"
UP_IMG=$(docker inspect vms27d-server-1 --format '{{.Image}}')
say "after upgrade server image: ${UP_IMG#sha256:} (baseline ${BASE_IMG#sha256:})"
chk "upgrade changed image" changed "$([ "$UP_IMG" = "$BASE_IMG" ] && echo same || echo changed)"
chk "upgrade version carries drill marker" yes "$(echo "$UP_VER" | grep -q 'drill' && echo yes || echo no)"
UP_COUNTS=$(counts); say "after upgrade counts: $UP_COUNTS"
chk "upgrade keeps row counts" "$BASE_COUNTS" "$UP_COUNTS"
chk "upgrade keeps admin login" yes "$(login_ok)"
docker logs vms27d-server-1 2>&1 | grep -E "Current version|Successfully applied|Schema .* up to date|is up to date" | tail -2 | tee -a "$OUT"

say ""
say "=== 3. 回滚：:prev 镜像 tag 还原并重建 ==="
docker tag vms27d-server:prev vms27d-server
docker tag vms27d-web:prev vms27d-web
docker compose up -d --force-recreate server web 2>&1 | tail -4 | tee -a "$OUT"
wait_healthy && say "healthy after rollback" || say "FAIL healthy after rollback"
RB_IMG=$(docker inspect vms27d-server-1 --format '{{.Image}}')
chk "rollback restores baseline image" "$BASE_IMG" "$RB_IMG"
RB_VER=$(ver); say "after rollback version: $RB_VER"
chk "rollback version has no drill marker" yes "$(echo "$RB_VER" | grep -q 'drill' && echo no || echo yes)"
RB_COUNTS=$(counts); say "after rollback counts: $RB_COUNTS"
chk "rollback keeps row counts" "$BASE_COUNTS" "$RB_COUNTS"
chk "rollback keeps admin login" yes "$(login_ok)"

say ""
say "=== 4. 恢复：删除命名卷 → 空库启动 → 导入备份 ==="
docker compose down -v 2>&1 | tail -4 | tee -a "$OUT"
docker compose up -d 2>&1 | tail -3 | tee -a "$OUT"
wait_healthy && say "healthy after empty-db start" || say "FAIL healthy after empty-db start"
EMPTY_COUNTS=$(counts); say "empty-db counts: $EMPTY_COUNTS"
chk "empty DB has no business rows" 0 "$(q 'SELECT (SELECT COUNT(*) FROM vehicle)+(SELECT COUNT(*) FROM track_point)+(SELECT COUNT(*) FROM alarm);')"
docker exec -i -e MYSQL_PWD="$MYSQL_ROOT_PASSWORD" vms27d-mysql-1 mysql -uroot < "$BK" 2>&1 | tail -3 | tee -a "$OUT"
REST_COUNTS=$(counts); say "restored counts: $REST_COUNTS"
chk "restore reproduces row counts" "$BASE_COUNTS" "$REST_COUNTS"
chk "restore keeps admin login" yes "$(login_ok)"
q "SELECT CONCAT('flyway_ok=',COUNT(*),' max_version=',MAX(version)) FROM flyway_schema_history WHERE success=1;" | tee -a "$OUT"

say ""
say "=== 5. Redis 重启可用 ==="
docker compose restart redis 2>&1 | tail -2 | tee -a "$OUT"
sleep 8
docker exec vms27d-redis-1 redis-cli ping | sed 's/^/redis ping=/' | tee -a "$OUT"

say ""
say "=== 6. 清理本轮项目、命名卷、临时镜像 tag ==="
docker compose down -v 2>&1 | tail -4 | tee -a "$OUT"
docker image rm vms27d-server:prev vms27d-web:prev vms27d-server:latest vms27d-web:latest >/dev/null 2>&1 \
  || say "image rm skipped (in use or absent)"
say "leftover containers: $(docker ps -a --filter name=vms27d --format '{{.Names}}' | tr '\n' ' ')"
say "leftover volumes: $(docker volume ls --filter name=vms27d --format '{{.Name}}' | tr '\n' ' ')"
say "leftover images: $(docker images --format '{{.Repository}}:{{.Tag}}' | grep vms27d | tr '\n' ' ')"
say "=== 27 drill3 end $(date -u +%FT%TZ) ==="
{ grep -c '^PASS' "$OUT" || true; } | sed 's/^/PASS=/' | tee -a "$OUT"
{ grep -c '^FAIL' "$OUT" || true; } | sed 's/^/FAIL=/' | tee -a "$OUT"
