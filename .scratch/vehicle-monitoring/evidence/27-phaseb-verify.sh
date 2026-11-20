#!/usr/bin/env bash
# 27 Phase B：容器内 version、seed 幂等、DB 核对、端到端模拟器、重启持久化。
# 凭据从运行中的 compose 容器读取，不打印、不落盘。
set -euo pipefail
cd "C:/Users/YuanS/Documents/paper/ja/vehicle-monitoring-system"
D=.scratch/vehicle-monitoring/evidence/logs
SENV=$(docker inspect vms-server-1 --format '{{range .Config.Env}}{{println .}}{{end}}')
MENV=$(docker inspect vms-mysql-1 --format '{{range .Config.Env}}{{println .}}{{end}}')
export VMS_DB_USERNAME=$(printf '%s\n' "$SENV" | grep '^VMS_DB_USERNAME=' | cut -d= -f2-)
export VMS_DB_PASSWORD=$(printf '%s\n' "$SENV" | grep '^VMS_DB_PASSWORD=' | cut -d= -f2-)
export VMS_BOOTSTRAP_ADMIN_USERNAME=$(printf '%s\n' "$SENV" | grep '^VMS_BOOTSTRAP_ADMIN_USERNAME=' | cut -d= -f2-)
export VMS_BOOTSTRAP_ADMIN_PASSWORD=$(printf '%s\n' "$SENV" | grep '^VMS_BOOTSTRAP_ADMIN_PASSWORD=' | cut -d= -f2-)
export MYSQL_ROOT_PASSWORD=$(printf '%s\n' "$MENV" | grep '^MYSQL_ROOT_PASSWORD=' | cut -d= -f2-)
export WEB_PORT=18090 VMS_SERVER_PORT=18091 VMS_TCP_PORT=19001
export VMS_GIT_COMMIT=$(git rev-parse --short HEAD)
echo "=== version ($(date -u +%FT%TZ)) ==="
docker compose run --rm --no-deps server version
echo "=== seed first ==="
docker compose run --rm server seed
echo "=== seed second (idempotent) ==="
docker compose run --rm server seed
echo "=== db counts ==="
docker compose exec -T -e MYSQL_PWD="$VMS_DB_PASSWORD" mysql \
  mysql -u"$VMS_DB_USERNAME" vms -N -e \
  "SELECT 'fleet',COUNT(*) FROM fleet UNION ALL SELECT 'vehicle',COUNT(*) FROM vehicle UNION ALL SELECT 'terminal',COUNT(*) FROM terminal UNION ALL SELECT 'driver',COUNT(*) FROM driver; SELECT plate_no,status FROM vehicle WHERE plate_no LIKE 'DEMO-%' ORDER BY plate_no; SELECT terminal_no,status FROM terminal WHERE terminal_no LIKE '99%' ORDER BY terminal_no;"
echo "=== wait 125s for binding history window ==="
python -c 'import time; time.sleep(125)'
echo "=== end-to-end simulator ($(date -u +%FT%TZ)) ==="
sed 's/^port=9000$/port=19001/' simulator/scenarios/demo-seed.conf > "$D/27-demo-seed.conf"
J=C:/Java/jdk-21.0.9/bin/java.exe
"$J" -cp "simulator/target/classes;protocol/target/classes" com.vms.simulator.ScenarioSimulator \
  --config "$D/27-demo-seed.conf" --output-dir "$D/27-demo-run"
echo "=== restart persistence ==="
docker compose restart
sleep 20
docker compose exec -T -e MYSQL_PWD="$VMS_DB_PASSWORD" mysql \
  mysql -u"$VMS_DB_USERNAME" vms -N -e \
  "SELECT 'persisted_vehicle',COUNT(*) FROM vehicle WHERE plate_no LIKE 'DEMO-%'; SELECT 'persisted_track',COUNT(*) FROM track_point;"
docker compose ps
