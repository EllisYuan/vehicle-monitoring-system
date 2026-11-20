#!/usr/bin/env bash
# 27 Phase B 第二轮：独立项目名 + 空卷完整部署；凭据仅存于进程环境，不打印不落盘。
set -euo pipefail
cd "C:/Users/YuanS/Documents/paper/ja/vehicle-monitoring-system"
D=.scratch/vehicle-monitoring/evidence/logs
gen() { python -c 'import secrets; print("".join(secrets.choice("abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789") for _ in range(28)))'; }
export COMPOSE_PROJECT_NAME=vms27b
export VMS_DB_USERNAME=vms VMS_DB_PASSWORD=$(gen) MYSQL_ROOT_PASSWORD=$(gen)
export VMS_BOOTSTRAP_ADMIN_USERNAME=vms27admin VMS_BOOTSTRAP_ADMIN_PASSWORD=$(gen)
export WEB_PORT=18092 VMS_SERVER_PORT=18093 VMS_TCP_PORT=19002
export VMS_GIT_COMMIT=$(git rev-parse --short HEAD)
export VMS_SUBNET=172.30.0.0/24 VMS_WEB_IP=172.30.0.10 VMS_TRUSTED_PROXIES=172.30.0.10/32
echo "=== up from empty volumes $(date -u +%FT%TZ) ==="
docker compose up -d
for i in $(seq 1 60); do
  st=$(docker inspect -f '{{.State.Health.Status}}' vms27b-web-1 2>/dev/null || echo none)
  [ "$st" = "healthy" ] && { echo "all healthy at check $i"; break; }
  sleep 5
done
docker compose ps
echo "=== empty-db migration log ==="
docker logs vms27b-server-1 2>&1 | grep -E "Current version|Successfully applied|Started Vehicle|初始管理员" | tail -5
echo "=== version command ==="
docker compose run --rm --no-deps server version
echo "=== seed first ==="
docker compose run --rm server seed 2>&1 | grep -E "演示档案 seed 完成|ERROR|Exception" || true
echo "=== seed second ==="
docker compose run --rm server seed 2>&1 | grep -E "演示档案 seed 完成|ERROR|Exception" || true
echo "=== db counts ==="
MENV=$(docker inspect vms27b-mysql-1 --format '{{range .Config.Env}}{{println .}}{{end}}')
MPW=$(printf '%s\n' "$MENV" | grep '^MYSQL_ROOT_PASSWORD=' | cut -d= -f2-)
docker exec -e MYSQL_PWD="$MPW" vms27b-mysql-1 mysql -uroot -N -e \
 "USE vms; SELECT 'flyway',COUNT(*),MAX(version) FROM flyway_schema_history WHERE success=1;
  SELECT 'tables',COUNT(*) FROM information_schema.tables WHERE table_schema='vms';
  SELECT 'demo_vehicles',COUNT(*) FROM vehicle WHERE plate_no LIKE 'DEMO-%';
  SELECT 'demo_terminals',COUNT(*) FROM terminal WHERE terminal_no LIKE '99%';"
echo "=== wait 125s for binding window ==="
python -c 'import time; time.sleep(125)'
echo "=== simulator $(date -u +%FT%TZ) ==="
sed 's/^port=9000$/port=19002/' simulator/scenarios/demo-seed.conf > "$D/27-demo-seed.conf"
C:/Java/jdk-21.0.9/bin/java.exe -cp "simulator/target/classes;protocol/target/classes" com.vms.simulator.ScenarioSimulator \
  --config "$D/27-demo-seed.conf" --output-dir "$D/27-demo-run2" | tail -6
echo "=== restart persistence ==="
docker compose restart
sleep 25
docker compose ps
docker exec -e MYSQL_PWD="$MPW" vms27b-mysql-1 mysql -uroot -N -e \
 "USE vms; SELECT 'persisted_demo_vehicles',COUNT(*) FROM vehicle WHERE plate_no LIKE 'DEMO-%';
  SELECT 'persisted_track',COUNT(*) FROM track_point;"
