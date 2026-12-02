#!/usr/bin/env bash
# 27 Phase B 补充演练（无外网版）：容器重建、镜像 tag 回滚、备份与恢复。
# 限制：当前网络不可达 repo.maven.apache.org（curl 返回 000），无法重建带新内容的镜像，
#       因此本脚本的“升级”仅为同一镜像的容器重建，“回滚”为镜像 tag 切换；均如实标注。
set -euo pipefail
cd "C:/Users/YuanS/Documents/paper/ja/vehicle-monitoring-system"
export COMPOSE_PROJECT_NAME=vms27c
D=.scratch/vehicle-monitoring/evidence
LOGS=$D/logs
OUT=$D/27-drill2.log
: > "$OUT"
say() { echo "$*" | tee -a "$OUT"; }
chk() { if [ "$2" = "$3" ]; then echo "PASS  $1 expected=$2 actual=$3" | tee -a "$OUT"
        else echo "FAIL  $1 expected=$2 actual=$3" | tee -a "$OUT"; fi; }

SENV=$(docker inspect vms27c-server-1 --format '{{range .Config.Env}}{{println .}}{{end}}')
MENV=$(docker inspect vms27c-mysql-1 --format '{{range .Config.Env}}{{println .}}{{end}}')
DB_USER=$(printf '%s\n' "$SENV" | grep '^VMS_DB_USERNAME=' | cut -d= -f2-)
DB_PW=$(printf '%s\n' "$SENV" | grep '^VMS_DB_PASSWORD=' | cut -d= -f2-)
ROOT_PW=$(printf '%s\n' "$MENV" | grep '^MYSQL_ROOT_PASSWORD=' | cut -d= -f2-)
ADMIN_U=$(printf '%s\n' "$SENV" | grep '^VMS_BOOTSTRAP_ADMIN_USERNAME=' | cut -d= -f2-)
ADMIN_P=$(printf '%s\n' "$SENV" | grep '^VMS_BOOTSTRAP_ADMIN_PASSWORD=' | cut -d= -f2-)
API=http://127.0.0.1:18095/api/v1
export VMS_DB_USERNAME=$DB_USER VMS_DB_PASSWORD=$DB_PW MYSQL_ROOT_PASSWORD=$ROOT_PW
export VMS_BOOTSTRAP_ADMIN_USERNAME=$ADMIN_U VMS_BOOTSTRAP_ADMIN_PASSWORD=$ADMIN_P
export WEB_PORT=18094 VMS_SERVER_PORT=18095 VMS_TCP_PORT=19003
export VMS_SUBNET=172.31.0.0/24 VMS_WEB_IP=172.31.0.10 VMS_TRUSTED_PROXIES=172.31.0.10/32
export VMS_GIT_COMMIT="$(git rev-parse --short HEAD)"

q() { docker exec -e MYSQL_PWD="$ROOT_PW" vms27c-mysql-1 mysql -uroot -N -e "USE vms; $1"; }
counts() { q "SELECT CONCAT('fleet=',(SELECT COUNT(*) FROM fleet),',vehicle=',(SELECT COUNT(*) FROM vehicle),',terminal=',(SELECT COUNT(*) FROM terminal),',driver=',(SELECT COUNT(*) FROM driver),',track=',(SELECT COUNT(*) FROM track_point),',alarm=',(SELECT COUNT(*) FROM alarm),',audit=',(SELECT COUNT(*) FROM audit_log));"; }
ver() { docker compose run --rm --no-deps server version 2>>"$OUT" | grep -E "application.version|build.time|git.commit" | tr '\n' ' '; }
login_ok() {
  curl -s -X POST "$API/auth/login" -H 'Content-Type: application/json' \
    -d "{\"username\":\"$ADMIN_U\",\"password\":\"$ADMIN_P\"}" \
    | python -c 'import sys,json;print("yes" if json.load(sys.stdin).get("token") else "no")' | tr -d '\r'
}
wait_healthy() { for i in $(seq 1 60); do st=$(docker inspect -f '{{.State.Health.Status}}' vms27c-web-1 2>/dev/null || echo none); [ "$st" = healthy ] && return 0; sleep 5; done; return 1; }

say "=== 27 drill2 start $(date -u +%FT%TZ) ==="
say "docker $(docker info --format '{{.ServerVersion}}') compose $(docker compose version --short)"
say "network: $(curl -s -o /dev/null -w '%{http_code}' --max-time 10 https://repo.maven.apache.org/maven2/ || true) (repo.maven.apache.org)"

say ""
say "=== 0. 基线 ==="
BASE_COUNTS=$(counts); say "counts: $BASE_COUNTS"
BASE_VER=$(ver); say "version: $BASE_VER"
BASE_IMG=$(docker inspect vms27c-server-1 --format '{{.Image}}')
say "server image: $BASE_IMG"

say ""
say "=== 1. 备份（mysqldump --single-transaction） ==="
BK=$LOGS/27-backup-vms.sql
docker exec -e MYSQL_PWD="$ROOT_PW" vms27c-mysql-1 \
  mysqldump -uroot --single-transaction --routines --triggers --events \
  --set-gtid-purged=OFF --databases vms > "$BK"
say "backup size=$(wc -c < "$BK") bytes sha256=$(sha256sum "$BK" | cut -d' ' -f1)"
say "backup CREATE TABLE count=$(grep -c '^CREATE TABLE' "$BK")"

say ""
say "=== 2. 升级：同一镜像容器重建（镜像内容未变更；新镜像构建因外网不可达未执行） ==="
docker compose up -d --force-recreate server web 2>&1 | tail -5 | tee -a "$OUT"
wait_healthy && say "healthy after recreate" || say "FAIL healthy after recreate"
UP_COUNTS=$(counts); say "after recreate counts: $UP_COUNTS"
chk "recreate keeps row counts" "$BASE_COUNTS" "$UP_COUNTS"
chk "recreate keeps admin login" yes "$(login_ok)"
UP_VER=$(ver); say "after recreate version: $UP_VER"
UP_IMG=$(docker inspect vms27c-server-1 --format '{{.Image}}')
chk "recreate uses same image" "$BASE_IMG" "$UP_IMG"

say ""
say "=== 3. 回滚：镜像 tag 切换后重建（内容与当前一致，验证 tag 回滚机制与数据保留） ==="
docker tag "vms27c-server:prev" "vms27c-server"
docker tag "vms27c-web:prev" "vms27c-web"
docker compose up -d --force-recreate server web 2>&1 | tail -5 | tee -a "$OUT"
wait_healthy && say "healthy after rollback" || say "FAIL healthy after rollback"
RB_COUNTS=$(counts); say "after rollback counts: $RB_COUNTS"
chk "rollback keeps row counts" "$BASE_COUNTS" "$RB_COUNTS"
chk "rollback keeps admin login" yes "$(login_ok)"
RB_VER=$(ver); say "after rollback version: $RB_VER"
RB_IMG=$(docker inspect vms27c-server-1 --format '{{.Image}}')
chk "rollback restores :prev image" "$(docker inspect vms27c-server:prev --format '{{.Id}}')" "$RB_IMG"

say ""
say "=== 4. 恢复：删除命名卷 → 空库启动 → 导入备份 ==="
docker compose down -v 2>&1 | tail -4 | tee -a "$OUT"
docker compose up -d 2>&1 | tail -3 | tee -a "$OUT"
wait_healthy && say "healthy after empty-db start" || say "FAIL healthy after empty-db start"
EMPTY_COUNTS=$(counts); say "empty-db counts: $EMPTY_COUNTS"
chk "empty DB has no demo vehicles" 0 "$(q 'SELECT COUNT(*) FROM vehicle WHERE plate_no LIKE "DEMO-%";')"
docker exec -i -e MYSQL_PWD="$ROOT_PW" vms27c-mysql-1 mysql -uroot < "$BK" 2>&1 | tail -3 | tee -a "$OUT"
REST_COUNTS=$(counts); say "restored counts: $REST_COUNTS"
chk "restore reproduces row counts" "$BASE_COUNTS" "$REST_COUNTS"
chk "restore keeps admin login" yes "$(login_ok)"
q "SELECT CONCAT('flyway_ok=',COUNT(*),' max_version=',MAX(version)) FROM flyway_schema_history WHERE success=1;" | tee -a "$OUT"

say ""
say "=== 5. Redis 重启可用 ==="
docker compose restart redis 2>&1 | tail -2 | tee -a "$OUT"
sleep 8
docker exec vms27c-redis-1 redis-cli ping | sed 's/^/redis ping=/' | tee -a "$OUT"

say ""
say "=== 6. 清理本轮 compose 项目与命名卷 ==="
docker compose down -v 2>&1 | tail -4 | tee -a "$OUT"
say "leftover containers: $(docker ps -a --filter name=vms27c --format '{{.Names}}' | tr '\n' ' ')"
say "leftover volumes: $(docker volume ls --filter name=vms27c --format '{{.Name}}' | tr '\n' ' ')"
say "=== 27 drill2 end $(date -u +%FT%TZ) ==="
{ grep -c '^PASS' "$OUT" || true; } | sed 's/^/PASS=/' | tee -a "$OUT"
{ grep -c '^FAIL' "$OUT" || true; } | sed 's/^/FAIL=/' | tee -a "$OUT"
