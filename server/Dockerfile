# 多阶段构建：根目录为构建上下文，仅打包 server 及其依赖（protocol）。
# 镜像版本固定；构建时通过 GIT_COMMIT 构建参数写入 version 命令输出。
FROM maven:3.9.9-eclipse-temurin-21 AS build

WORKDIR /workspace
ARG GIT_COMMIT=unknown
COPY . .
RUN mvn -B -pl server -am -DskipTests -Dgit.commit="${GIT_COMMIT}" package

FROM eclipse-temurin:21.0.9_10-jre-jammy

# 非 root 运行；应用只写自己的临时目录，不写工作目录
RUN groupadd --system --gid 10001 vms \
    && useradd --system --uid 10001 --gid vms --no-create-home --home-dir /app --shell /usr/sbin/nologin vms \
    && mkdir -p /app \
    && chown vms:vms /app

WORKDIR /app
COPY --from=build --chown=vms:vms /workspace/server/target/server-*.jar /app/app.jar
COPY --chown=vms:vms server/docker-entrypoint.sh /app/docker-entrypoint.sh
RUN chmod 0755 /app/docker-entrypoint.sh

USER vms
EXPOSE 8080 9000
ENTRYPOINT ["/app/docker-entrypoint.sh"]
