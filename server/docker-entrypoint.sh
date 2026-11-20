#!/bin/sh
# 容器入口：默认启动服务；version 只读版本资源，不连接数据库；seed 以非 Web 模式执行演示档案。
set -eu
# 允许通过 JAVA_OPTS 覆盖 JVM 参数；按空格拆分是有意为之
JAVA_OPTS="${JAVA_OPTS:--XX:MaxRAMPercentage=75}"

case "${1:-}" in
  version)
    shift
    # shellcheck disable=SC2086
    exec java $JAVA_OPTS \
      -Dloader.main=com.vms.deploy.VersionCommand \
      -cp /app/app.jar \
      org.springframework.boot.loader.launch.PropertiesLauncher "$@"
    ;;
  seed)
    shift
    # shellcheck disable=SC2086
    exec java $JAVA_OPTS -jar /app/app.jar \
      --spring.main.web-application-type=none \
      --vms.seed.demo=true "$@"
    ;;
  *)
    # shellcheck disable=SC2086
    exec java $JAVA_OPTS -jar /app/app.jar "$@"
    ;;
esac
