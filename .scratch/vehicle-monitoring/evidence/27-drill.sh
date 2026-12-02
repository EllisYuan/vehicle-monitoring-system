#!/usr/bin/env bash
# 27 Phase B 补充演练：升级、回滚、备份、恢复（本机 Docker Desktop + vms27c 临时项目）。
# 不判 AC34：宿主不是独立 Linux 单机；结果只作本机补充证据。
# 凭据从运行中的容器读取，不打印、不落盘。
set -euo pipefail
cd "C:/Users/YuanS/Documents/paper/ja/vehicle-monitoring-system"
export COMPOSE_PROJECT_NAME=vms27c
# 让“升级”产生的镜像与当前 :prev 可区分（同一 commit + drill 标记），version 输出可核对
export VMS_GIT_COMMIT="$(git rev-parse --short HEAD)-drill"
D=.scratch/vehicle-monitoring/evidence
LOGS=$D/logs
OUT=$D/27-drill.log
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
# 供 docker compose 解析与 run 使用；值只在本进程内，不打印不落盘
export VMS_DB_USERNAME=$DB_USER VMS_DB_PASSWORD=$DB_PW MYSQL_ROOT_PASSWORD=$ROOT_PW
export VMS_BOOTSTRAP_ADMIN_USERNAME=$ADMIN_U VMS_BOOTSTRAP_ADMIN_PASSWORD=$ADMIN_P
export WEB_PORT=18094 VMS_SERVER_PORT=18095 VMS_TCP_PORT=19003
export VMS_SUBNET=172.31.0.0/24 VMS_WEB_IP=172.31.0.10 VMS_TRUSTED_PROXIES=172.31.0.10/32
q() { docker exec -e MYSQL_PWD="$ROOT_PW" vms27c-mysql-1 mysql -uroot -N -e "USE vms; $1"; }
counts() { q "SELECT CONCAT('fleet=',(SELECT COUNT(*) FROM fleet),',vehicle=',(SELECT COUNT(*) FROM vehicle),',terminal=',(SELECT COUNT(*) FROM terminal),',driver=',(SELECT COUNT(*) FROM driver),',track=',(SELECT COUNT(*) FROM track_point),',alarm=',(SELECT COUNT(*) FROM alarm),',audit=',(SELECT COUNT(*) FROM audit_log));"; }
login_ok() {
  local body
  body=$(curl -s -X POST "$API/auth/login" -H 'Content-Type: application/json' \
    -d "{\"username\":\"$ADMIN_U\",\"password\":\"$ADMIN_P\"}")
  echo "$body" | python -c 'import sys,json;print("yes" if json.load(sys.stdin).get("token") else "no")'
}
ver() { docker compose run --rm --no-deps server version 2>>"$OUT" | grep -E "application.version|build.time|git.commit" | tr '\n' ' '; }

say "=== 27 drill start $(date -u +%FT%TZ) ==="
say "docker $(docker info --format '{{.ServerVersion}}') compose $(docker compose version --short)"

say ""
say "=== 0. 基线 ==="
BASE_COUNTS=$(counts); say "counts: $BASE_COUNTS"
BASE_VER=$(ver); say "version: $BASE_VER"
BASE_IMG=$(docker inspect vms27c-server-1 --format '{{.Image}}' | cut -c8-19)
BASE_WEB=$(docker inspect vms27c-web-1 --format '{{.Image}}' | cut -c8-19)
say "server image: $BASE_IMG web image: $BASE_WEB"
docker tag "vms27c-server" "vms27c-server:prev"
docker tag "vms27c-web" "vms27c-web:prev"
say "tagged current images as :prev"

say ""
say "=== 1. 备份（mysqldump，单事务一致性快照） ==="
BK=$LOGS/27-backup-vms.sql
docker exec -e MYSQL_PWD="$ROOT_PW" vms27c-mysql-1 \
  mysqldump -uroot --single-transaction --routines --triggers --events \
  --set-gtid-purged=OFF --databases vms > "$BK"
say "backup size=$(wc -c < "$BK") bytes sha256=$(sha256sum "$BK" | cut -d' ' -f1)"
grep -c "^CREATE TABLE" "$BK" | sed 's/^/backup CREATE TABLE count=/' | tee -a "$OUT"

say ""
say "=== 2. 升级演练：同 commit 重建镜像 → 保留数据卷重建容器 ==="
docker compose build server web 2>&1 | tail -6 | tee -a "$OUT"
docker compose up -d --force-recreate server web 2>&1 | tail -5 | tee -a "$OUT"
for i in $(seq 1 60); do
  st=$(docker inspect -f '{{.State.Health.Status}}' vms27c-web-1 2>/dev/null || echo none)
  [ "$st" = healthy ] && break; sleep 5
done
UP_VER=$(ver); say "after upgrade version: $UP_VER"
UP_IMG=$(docker inspect vms27c-server-1 --format '{{.Image}}' | cut -c8-19)
say "after upgrade server image: $UP_IMG (before $BASE_IMG)"
UP_COUNTS=$(counts); say "after upgrade counts: $UP_COUNTS"
chk "upgrade keeps row counts" "$BASE_COUNTS" "$UP_COUNTS"
chk "upgrade keeps admin login" yes "$(login_ok)"
docker logs vms27c-server-1 2>&1 | grep -E "Current version|Successfully applied|Schema .* is up to date" | tail -2 | tee -a "$OUT"

say ""
say "=== 3. 回滚演练：把 :prev 镜像重打为当前 tag 并重建 ==="
docker tag "vms27c-server:prev" "vms27c-server"
docker tag "vms27c-web:prev" "vms27c-web"
docker compose up -d --force-recreate server web 2>&1 | tail -5 | tee -a "$OUT"
for i in $(seq 1 60); do
  st=$(docker inspect -f '{{.State.Health.Status}}' vms27c-web-1 2>/dev/null || echo none)
  [ "$st" = healthy ] && break; sleep 5
done
RB_VER=$(ver); say "after rollback version: $RB_VER"
RB_IMG=$(docker inspect vms27c-server-1 --format '{{.Image}}' | cut -c8-19)
chk "rollback restores previous image" "$BASE_IMG" "$RB_IMG"
RB_COUNTS=$(counts); say "after rollback counts: $RB_COUNTS"
chk "rollback keeps row counts" "$BASE_COUNTS" "$RB_COUNTS"
chk "rollback keeps admin login" yes "$(login_ok)"

say ""
say "=== 4. 恢复演练：删除数据卷 → 空库启动 → 导入备份 ==="
docker compose down -v 2>&1 | tail -4 | tee -a "$OUT"
docker compose up -d 2>&1 | tail -3 | tee -a "$OUT"
for i in $(seq 1 90); do
  st=$(docker inspect -f '{{.State.Health.Status}}' vms27c-web-1 2>/dev/null || echo none)
  [ "$st" = healthy ] && break; sleep 5
done
EMPTY_COUNTS=$(counts); say "empty-db counts: $EMPTY_COUNTS"
docker exec -i -e MYSQL_PWD="$ROOT_PW" vms27c-mysql-1 mysql -uroot < "$BK" 2>&1 | tail -3 | tee -a "$OUT"
REST_COUNTS=$(counts); say "restored counts: $REST_COUNTS"
chk "restore reproduces row counts" "$BASE_COUNTS" "$REST_COUNTS"
chk "restore keeps admin login" yes "$(login_ok)"
docker exec -e MYSQL_PWD="$ROOT_PW" vms27c-mysql-1 mysql -uroot -N -e \
  "USE vms; SELECT CONCAT('flyway_ok=',COUNT(*),' max_version=',MAX(version)) FROM flyway_schema_history WHERE success=1;" | tee -a "$OUT"

say ""
say "=== 5. Redis 卷持久化 ==="
docker compose restart redis 2>&1 | tail -2 | tee -a "$OUT"
sleep 10
docker exec vms27c-redis-1 redis-cli ping | sed 's/^/redis ping=/' | tee -a "$OUT"

say ""
say "=== 6. 清理：删除本轮 compose 项目与命名卷 ==="
docker compose down -v 2>&1 | tail -4 | tee -a "$OUT"
docker ps -a --filter name=vms27c --format '{{.Names}}' | tee -a "$OUT"
docker volume ls --filter name=vms27c --format '{{.Name}}' | tee -a "$OUT"
say "=== 27 drill end $(date -u +%FT%TZ) ==="
{ grep -c '^PASS' "$OUT" || true; } | sed 's/^/PASS=/' | tee -a "$OUT"
{ grep -c '^FAIL' "$OUT" || true; } | sed 's/^/FAIL=/' | tee -a "$OUT"
