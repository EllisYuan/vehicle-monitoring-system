# 车辆监控系统

面向单家道路货运企业、多车队的本科毕业设计。业务工程自任务 01 起建立，已完成登录与权限、车队/车辆/终端/司机档案与历史关联、终端接入与可靠位置、轨迹与分区保留、超速/离线/定位无效/围栏报警与处置、指令、订阅撤权、通知重试、监控统计、Excel 导出与审计查询等实现；01—23、25 已验收，14 与 22 的补验见[本轮记录](.scratch/vehicle-monitoring/evidence/14-verification.md#2026-11-20-集成复验基线-7ff0db2)与[22 补验](.scratch/vehicle-monitoring/evidence/22-verification.md#10-2026-11-20-补验第二轮跨运行比对与-mysql-核对)；24（性能验收未完成）代码已合入但状态 `blocked`；26 已完成开发环境真实底图、已知点瓦片与 attribution 验证（[26 补验](.scratch/vehicle-monitoring/evidence/26-verification.md#7-2026-11-20-真实-key-开发环境验证)），额度/条款与部署网络未验证，保持 `blocked`。任务 27 已完成部署产物（Dockerfile、Compose、Nginx、seed/version 命令、部署说明）与代理感知的登录限速修复，并在本机 Docker Desktop 空卷验证了 migration、seed、version、CLI 端到端、重启持久化与浏览器页面（[Phase B 记录](.scratch/vehicle-monitoring/evidence/27-verification.md#7-2026-11-20-phase-b本机-docker-desktop-空环境部署)），同时修复了 WS 握手 403 与 Docker 网段冲突；独立 Linux 单机部署与 AC01-33 全量回归尚未执行，不能把本仓库现有配置当作部署已验证。

## 阅读入口

- [开发任务索引](.scratch/vehicle-monitoring/README.md)：用户已批准的 27 个独立 tickets、直接依赖和验收分工；01—23、25 `resolved`，24、26、27 `blocked`。
- [车辆监控系统 Spec](.scratch/vehicle-monitoring/spec.md)：用户故事、实现决策与验收场景。
- [任务 27 验证记录](.scratch/vehicle-monitoring/evidence/27-verification.md)：AC01-34 汇总骨架与 Phase B 待执行项。
- [验证记录目录](.scratch/vehicle-monitoring/evidence/)：各任务的已执行、未执行与已知偏差；具体入口以任务索引为准。

- [系统设计方案](docs/design/系统设计方案.md)：技术栈、模块化单体、项目结构、业务规则、数据模型、实施与验收。
- [部署说明](docs/deploy/部署说明.md)：Docker Compose 前置条件、首次部署、seed/version、升级回滚、备份与故障排查（Phase A 编写，未在空环境执行）。
- [方案对齐记录](docs/design/方案对齐.md)：逐轮决策追溯。
- [GLOSSARY](GLOSSARY.md)：业务术语。
- [ADR](docs/adr/)：边界、协议、地图、架构与可靠性取舍。
- [Issue tracker 规则](docs/agents/issue-tracker.md)：使用 `.scratch/<feature>/` 管理 spec 与 ticket。

## 当前工程

```text
pom.xml                 聚合 POM（protocol、server、simulator）
protocol/               独立 JT/T 808-2019 codec 与 fixture 单测
simulator/              最小真实 TCP JT/T 808 模拟终端 CLI；scenarios/ 为可重复场景配置
server/                 Spring Boot 4.1.2 / JDK 21 / Sa-Token 1.46.0 / MyBatis-Plus 3.5.18 / Flyway
web/                    Vue 3.5 + TypeScript + Vite 8；Dockerfile 与 nginx.conf 用于容器部署
docker-compose.yml      MySQL 8.4 / Redis 8.4 / server / web 单机编排，固定镜像版本
server/Dockerfile       后端多阶段构建；server/docker-entrypoint.sh 提供 version 与 seed 命令
docs/deploy/            部署说明（前置条件、seed/version、升级回滚、备份、故障排查）
```

实测版本：JDK 21.0.9、Maven 3.9.12、Node 24.11.1、pnpm 10.16.1、MySQL 8.4、Redis 8.4.0。部署镜像版本、资源前置与端口以 `docs/deploy/部署说明.md` 为准。后端启动前提与命令见 `.env.example` 与 `server/src/main/resources/application.yml`；首次在空库启动必须提供 `VMS_BOOTSTRAP_ADMIN_USERNAME`、`VMS_BOOTSTRAP_ADMIN_PASSWORD`，仓库不含默认密码。初始管理员由启动配置一次性建立，演示档案须单独执行 seed，migration 不生成模拟业务数据。

验证：后端 `mvn test`（真实 MySQL 8.4 + Redis，单 fork、测试类顺序运行退出，Ryuk 自动清理；MySQL 512 MiB、Redis 128 MiB 上限）。前端 `pnpm --dir web typecheck`、`pnpm --dir web lint`、`pnpm --dir web build`。

Docker Compose 入口（单机）：复制 `.env.example` 为 `.env` 并填写数据库密码、初始管理员与可选的天地图 key，然后 `docker compose up -d --build`；首次空库由 Flyway 自动执行 migration，初始管理员由 `.env` 一次性建立；演示档案用 `docker compose run --rm server seed` 单独生成（可重复执行），版本用 `docker compose run --rm --no-deps server version` 查看。上述命令与部署前置、升级回滚、备份恢复见 [部署说明](docs/deploy/部署说明.md)；Phase A 未在空 Linux 单机执行，不能据此声称部署已通过。

真实浏览器与后端的统一入口为 `./mvnw -Dvms.browser-tests=true test`：自动启动独立测试库、随机端口后端和 Vite，使用随机临时管理员运行 Playwright，结束停止子进程与容器。前提为已安装 web 依赖和对应 Chromium；本机已有浏览器可通过 `VMS_E2E_CHROMIUM` 指定，不能把本机绝对路径写进配置。只跑该入口可使用 `-Dtest=BrowserFlowTest`。手动运行 `pnpm --dir web test:e2e` 时需要设置真实运行的后端与测试管理员，缺少变量会 skip；统一入口会提供变量，防止把 skip 当通过。

`../explore/` 保留旧规划与调研出处，已标记历史状态；旧 schema.sql 和预填通过的测试表不能作为新项目建库或测试证据。
