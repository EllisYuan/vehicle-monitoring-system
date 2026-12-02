# 27: 空环境部署与最终交付验收

Status: blocked
Labels: ready-for-agent
Type: task
Blocked by: 19, 20, 21, 23, 24, 25, 26

## What to build

在全新 Linux 单机按交付文档以 Docker Compose 部署：空库执行 migration，以非默认管理员配置初始化，独立 seed 命令生成模拟档案，启动后端、前端、MySQL、Redis，运行模拟器 CLI 完成一次端到端场景。部署脚本可重复执行，migration 与 seed 分离，数据卷持久化并在重启后保留；文档写明 Docker 版本、端口、磁盘、内存、账户与 key 等前置条件及回滚方式。验证真实底图（依赖 26）、版本命令输出、环境配置不含密钥。整理部署文档与 AC 状态汇总，汇总表列出每项 AC 的主责票与证据位置，未通过项保留责任票链接。执行 AC01-33 全量回归，逐项标注通过、失败、未执行或仅静态检查，并附命令、环境、结果与证据，不得预填通过。补充复验：报警后轨迹点关联、司机历史（事件发生时关联司机）、权限矩阵全项。不修改原始 Word。

## Spec coverage

主：AC34。全量回归：AC01-33。次：US86、US87、US90、AC01。详见 [spec](../spec.md)。

## Acceptance criteria

- [ ] 空 Linux 单机按文档部署成功，migration 从零执行（migration 从零已在 Windows+Docker Desktop 空卷执行至 v15；未在独立 Linux 单机）
- [x] 非默认管理员由部署配置建立，日志无凭证（`vms27admin` 由 compose 环境建立，日志无密码）
- [x] 独立 seed 生成档案，不混入 migration（`server seed` 两次：首次 +3，第二次全部已存在；未写 `flyway_schema_history`）
- [x] CLI 完成一次端到端通信与场景验证（`demo-seed.conf` 3/3 终端 OK，41 sent/40 acks，RUN SUCCESS）
- [ ] 真实底图在部署网络可用（本轮部署未注入 key；未执行）
- [x] 版本命令可用，配置与仓库无密钥（`version` 退出码 0，输出无凭证；仓库与提交不含 key/密码）
- [ ] AC01-33 每项有状态与证据（仅骨架，状态未回填）
- [ ] 报警后轨迹点、司机历史、权限矩阵补充复验（步骤已有，未执行）
- [x] 不修改原始 Word

## Scope boundaries

不写论文正文、不改 Word；不做多机高可用与集群；不以本地开发环境代替空环境；不补做前票未完成的功能测试并把结果记为通过；不提交真实凭证。

## Validation

在真实 Linux 主机以浏览器、TCP、HTTP、WS 与真实 MySQL 执行部署与回归；部署与全量回归在交付前从空环境一次性执行，记录开始与结束时间、主机配置、版本、命令与证据路径。未执行项如实写未执行。

## Comments

依赖 26 完成真实底图；汇总表不得预填，失败与未执行项须保留。AC01-33 的主责票仍各自保留证据，本票只做汇总与补充复验。空环境部署若因上游票失败受阻，按实际失败记录并保持 blocked，不以本地开发环境替代。

任务02复核移交：当前登录来源取直接 remoteAddr。部署到 Nginx 后需只信任受控代理传来的客户端地址，并阻止伪造转发头；用两个真实来源验证失败限速不会因代理地址相同变成全员共享桶。此项随本票真实反向代理部署验收，任务02不宣称已通过。

## Answer

**Phase A 已完成（2026-11-18），Phase B 未执行；本票保持 `claimed`，不得判 AC34 或 AC01-33 通过。**

Phase A 交付：

- **部署产物**：根 `docker-compose.yml`（mysql:8.4.7、redis:8.4.0、server、web；命名卷、healthcheck、`depends_on`、固定镜像版本、环境变量从 `.env` 注入）、`server/Dockerfile`（多阶段 Maven 3.9.9 → JRE 21，非 root，暴露 8080/9000）、`web/Dockerfile`（Node 24.11.1 + Nginx 1.27.4）、`web/nginx.conf`（SPA、`/api` 与 `/ws` upgrade 反向代理）、`.dockerignore`、`.env.example` 增补。
- **seed 命令**：`docker compose run --rm server seed` → `DemoSeedService`/`DemoSeedRunner`，非 Web 模式运行后自动退出；固定前缀 `DEMO-FLEET`、`DEMO-A001..003`、`DEMO-D001..003`，终端号因 `ck_terminal_no` 的 20 位数字约束使用 `99000000000000000001..003`；可重复执行，已存在记录不改写，冲突不改写并以退出码 2 报告；不写 `flyway_schema_history`、不新增/修改 migration、不创建账号。
- **version 命令**：`docker compose run --rm --no-deps server version` → `VersionCommand` 读取构建期 `version.properties`，输出 application.version / build.time / git.commit；不启动 Spring、不连接 MySQL/Redis、不输出凭证。`GIT_COMMIT` 由 compose 构建参数注入，缺省 `unknown`。
- **代理感知限速修复**：新增 `ClientAddressProperties`/`ClientAddressResolver`，`AuthController` 登录限速 key 与审计 `sourceIp` 共用同一解析值。默认不信任任何转发头；只有直接来源命中受信代理（地址/CIDR 列表 + 开关）时才读取 `X-Forwarded-For`/`X-Real-IP`；多级代理从右向左跳过受信跳；非法头回退；非受信来源伪造头一律忽略。compose 只信任 web 容器静态地址 `172.28.0.10/32`，Nginx 以 `$remote_addr` 覆盖 XFF。既有测试未改动、未放宽。
- **TCP 绑定地址**：`vms.access.bind-address`（默认 `127.0.0.1`），compose 设 `0.0.0.0` 以暴露 9000；既有测试仍用 `tcpPort=0` 与回环地址。
- **文档与汇总**：`docs/deploy/部署说明.md`（Docker/端口/磁盘/内存/账户/key 前置、首次部署、seed/version、启停与持久化、升级与回滚、备份恢复、故障排查、`.env` 不入库、无默认密码）；根 `README.md` 更新当前工程与运行入口，未写“已通过”；`evidence/27-verification.md` 含 AC01-34 汇总骨架（状态列全部“未执行（Phase B）”，只引用已存在的 `NN-verification.md`）及报警后轨迹点、司机历史、权限矩阵三项补充复验步骤。

Phase A 实际执行（非部署验证）：

- 全局锁内 `mvnw.cmd -B -f <worktree>/pom.xml -DskipTests package`：BUILD SUCCESS（四模块），日志 `evidence/27-build.log`。
- 全局锁内纯 JUnit：`ClientAddressResolverTest` 13 项 + `DeploymentCommandTest` 3 项，`Tests run: 16, Failures: 0, Errors: 0, Skipped: 0`，日志 `evidence/27-unit-tests.log`；未启动 Spring、MySQL、Redis 或容器。
- `VersionCommand` 以 `PropertiesLauncher` 从 jar 运行，退出码 0，输出见 `evidence/27-version-command.log`。
- `docker compose --env-file .env.example -f docker-compose.yml config` 静态解析成功，见 `evidence/27-compose-config.log`（仅客户端解析，未 `build`/`up`）。

Phase B 待执行：

1. 在全新 Linux 单机按部署说明拉取/构建镜像（记录 digest），空库执行 migration，首次管理员登录，日志凭证扫描。
2. 容器内执行 version 与 seed（首次 + 重复），核对演示档案与重复语义。
3. 运行 `simulator/scenarios/demo-seed.conf` 完成端到端 TCP/HTTP/WS 场景。
4. 验证启停/重启后 MySQL 与 Redis 命名卷数据保留；升级与回滚、备份恢复各演练一次。
5. 两个真实来源经 Nginx 验证限速不串桶；直接访问 8080 伪造 `X-Forwarded-For` 被忽略。
6. 执行 AC01-33 全量回归并回填 `27-verification.md` 状态、命令、环境与证据；完成报警后轨迹点、司机历史、权限矩阵补充复验。

未执行原因：

- **全新 Linux 单机**：Phase A 严禁启动任何容器或服务（避免污染并行性能测量的 p95），且当前仅有同一物理机上的 WSL2/Docker Desktop，不能冒充干净独立主机；`docker compose up`、`docker build`、Testcontainers、Spring Boot 均未执行。
- **AC30 真实底图**：ticket 26 仍 blocked，缺用户真实天地图 key 与部署网络；未以占位图层判通过。
- **AC32 / AC31 等**：分别依赖 ticket 24 的验收状态与 ticket 22 的可重复性结论，本票不预填。
- 未修改 `spec.md`、其他 ticket、`docs/design/系统设计方案.md`；未新增或修改 migration；未提交真实凭证/key/token。

### 2026-11-20 合并与容器 version 验证

- 27 分支（`73aab05` + `597ff0e` 组件注册修复）已合入集成分支 `a39ac15`；合并后全模块 `package` BUILD SUCCESS，`ClientAddressResolverTest` 13 项 + `DeploymentCommandTest` 3 项通过。
- 运行中的 Docker 部署容器内 `/app/docker-entrypoint.sh version`：退出码 0，输出版本、构建时间与 `git.commit`，无凭证（`evidence/27-version-in-container.log`）。该容器由 27 分支源码构建，不是本仓库 compose 的全新部署。
- Phase B 用户选择在本机 Docker Desktop 执行 compose 部署；构建/启动已发起，结果待实际日志回填。宿主为 Windows，不是独立 Linux 单机，AC34 会记录该限制。

### 2026-11-20 Phase B（本机 Docker Desktop）

已完成并留证（详见 `evidence/27-verification.md` §7）：

- `docker compose build` 成功；空命名卷启动：Flyway `<< Empty Schema >>` → 14 个 migration 至 v15、30 张表；首次启动建立 `vms27admin`，日志无密码。
- `server version`：退出码 0，含 application.version/build.time/git.commit，无凭证。
- `server seed` 两次：首次车队 +1/车辆 +3/终端 +3/司机 +3，第二次全部已存在；未写入 `flyway_schema_history`，migration 不生成演示数据。
- 端到端：`demo-seed.conf` 经真实 TCP 3/3 终端 OK（41 sent/40 acks），`RUN SUCCESS`。
- 重启：`docker compose restart` 后 3 辆 DEMO 车辆、102 条轨迹保留。
- 浏览器经 Nginx 登录监控页：`● 实时连接已建立`、WS 保持、3 辆车辆、console error 0。

发现并修复：

1. **WS 握手 403**（`/ws/monitor`）：`web/nginx.conf` 的 `/ws/` 用 `$host` 丢端口，Spring 同源校验拒绝；改 `$http_host` 后修复并经浏览器复验。
2. **Docker 网段冲突**：默认 `172.28.0.0/24` 与宿主已有网络冲突；compose 改为 `VMS_SUBNET`/`VMS_WEB_IP` 可覆盖（默认值不变），部署说明补充说明。本轮以 `172.30.0.0/24` 部署。

未执行：独立 Linux 单机、真实底图部署网络（key 未写入持久化配置）、两个真实来源限速验证、升级/回滚与备份恢复演练、AC01-33 全量回归。

结论：AC34 及 AC01-33 全量回归未完成，本票保持 `blocked`；不得以本机 Windows 部署冒充空 Linux 单机。

### 2026-12-02：本机全量回归、补充复验与部署演练（补充证据，不判 AC34）

详见 [evidence/27-verification.md §8](../../evidence/27-verification.md)。

已完成：

- **全量自动化回归**：`mvnw.cmd -B "-Dvms.browser-tests=true" test` → BUILD SUCCESS；protocol 64 项、server 243 项（Failures 0 / Errors 0 / Skipped 6）、simulator 27 项，Playwright 46 场景全部通过；无 Testcontainers 残留。合并前修复后再跑一次：protocol 64 项、server 245 项（Failures 0 / Errors 0 / Skipped 6）、simulator 27 项，Playwright 46 场景通过。Skipped 6 为 24/25 号性能与容量 harness 的显式开关跳过。
- **空卷部署与端到端**（独立项目 `vms27d`/`vms27c`，随机端口与凭证）：空库 14 个 migration 至 v15；非默认管理员；seed 首插/重复幂等；模拟器 3/3 终端 OK（41 sent/40 acks）。
- **3.1 报警后轨迹点**：报警详情 `position` 与 `track_point` 同一 `gps_time` 值一致；但该点经抽稀后不在轨迹展示点中 → **FAIL**（见下）。
- **3.2 司机历史**：改绑司机后报警快照仍为事件时司机；绑定区间按 `effective_from/effective_to` 可追溯。PASS。
- **3.3 权限矩阵**：三角色 × 车辆/报警/统计/导出/处置/指令/围栏/账号/审计/保留期/重投/WS ticket 逐项核对，27 项 PASS。
- **升级/回滚/备份/恢复**：重建镜像升级（`git.commit` 变化）→ `:prev` tag 回滚 → 删卷空库 → 导入 `mysqldump` 备份逐表一致 → Redis 重启 `PONG` → 项目与卷清理无残留。11 项 PASS；1 项 FAIL 为审计行随登录增加，判定口径问题非缺陷。
- AC01-33 汇总骨架状态已按本轮实际执行回填（§2 表）。

发现并修复：

- 平台侧超速报警的触发点在 `track_point.alarm_flag` 上为 0，轨迹抽稀不为其设锚点，导致 AC22“关键点保留”在真实报警场景不成立。已采用方案①：`TrackQueryService` 增加窗口内报警锚点，将 `start_time`/`last_time`/`recovered_at` 映射到各时刻之前最近的轨迹点（与报警详情同口径，覆盖无同秒点的离线报警），按 `fleet_id_at_event` 过滤，原始数据不改；新增两个 `TrackQueryFlowTest` 用例，`TrackQueryFlowTest` 10/10 通过，端到端补充复验 `PASS=28 / FAIL=0`，浏览器回归 46 场景全通过（`27-track-anchor-test.log`、`27-supplement-rerun.log`、`27-anchor-browser.log`）。

仍未执行 / 本票保持 blocked：

- 独立 Linux 单机部署与全量回归（AC34）：本机为 Windows 11 + Docker Desktop。
- 真实底图在部署网络可用（AC30）：真实 key 不写入持久化部署配置；账户额度/条款需登录控制台。
- 两个真实来源经 Nginx 的限速分桶：单机来源均为 Docker 网关。
- AC32 默认口径重复测量：宿主内存不足，由 24 号记录。
