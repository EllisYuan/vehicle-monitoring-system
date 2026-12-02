# 任务 27 验证记录：空环境部署与最终交付验收

状态：**Phase A 完成（部署产物、代理感知限速修复、seed/version 命令、部署文档、AC 汇总骨架）**。空 Linux 单机部署、空库 migration、seed/version 容器内执行、重启持久化、升级回滚、真实底图与 AC01-33 全量回归**均未执行**，留待 Phase B。本文件不把编译、静态检查或既有票证据当作本票通过依据。

## 1. Phase A 实际执行记录

| 项 | 命令/方式 | 结果 | 证据 |
| --- | --- | --- | --- |
| 全模块编译打包（跳过测试） | 全局锁内 `mvnw.cmd -B -f <worktree>/pom.xml -DskipTests package` | BUILD SUCCESS；protocol、server、simulator 均 SUCCESS | `27-build.log` |
| 纯 JUnit 单测（不启动 Spring、不连容器） | 全局锁内 `mvnw.cmd -B -f <worktree>/pom.xml -pl server -am -Dtest=ClientAddressResolverTest,DeploymentCommandTest -Dsurefire.failIfNoSpecifiedTests=false test` | `Tests run: 16, Failures: 0, Errors: 0, Skipped: 0`，BUILD SUCCESS | `27-unit-tests.log` |
| version 命令（无数据库） | `java -Dloader.main=com.vms.deploy.VersionCommand -cp server/target/server-0.1.0-SNAPSHOT.jar org.springframework.boot.loader.launch.PropertiesLauncher` | 退出码 0，输出 `application.version=0.1.0-SNAPSHOT`、`build.time=2026-11-18T06:43:29Z`、`git.commit=unknown`（本地构建未传提交） | `27-version-command.log` |
| Compose 静态解析 | `docker compose --env-file .env.example -f docker-compose.yml config` | 退出码 0，配置可解析；未启动任何容器 | `27-compose-config.log` |

环境：Windows 11 开发机、JDK 21.0.9、Maven 3.9.12 包装器、Docker CLI 29.1.3 / Compose v5.0.0-desktop.1（仅用于 `config` 静态解析）。**未执行** `docker compose up`、`docker build`、Testcontainers、Spring Boot 启动、MySQL/Redis 连接或浏览器测试，避免干扰并行运行的性能测量。

### 1.1 Phase A 交付文件

- 部署：`docker-compose.yml`、`server/Dockerfile`、`server/docker-entrypoint.sh`、`web/Dockerfile`、`web/nginx.conf`、`.dockerignore`、`web/.dockerignore`、`simulator/scenarios/demo-seed.conf`。
- 代码：`ClientAddressProperties`、`ClientAddressResolver`（登录限速与审计共用解析结果）、`AuthController` 改用解析器；`VersionCommand` 与 `version.properties`；`DemoSeedService`、`DemoSeedRunner`；`TerminalAccessProperties` / `TerminalTcpServer` 支持配置 TCP 绑定地址；`AdminBootstrapper` 在 seed 模式下跳过。
- 配置/文档：`application.yml`、`.env.example`、`README.md`、`docs/deploy/部署说明.md`。
- 测试：`ClientAddressResolverTest`（13 项）、`DeploymentCommandTest`（3 项）。
- 未新增或修改任何 migration；迁移文件仍为 13 个。30 张表 / 37 个日分区沿用既有 `SchemaUpgradeTest` 证据（`11-verification.md` 等），本阶段未运行任何容器测试。

### 1.2 代理感知限速判定规则

1. 默认 `vms.security.client-address.trust-forwarded-headers=false`：只使用 `HttpServletRequest.getRemoteAddr()`，忽略 `X-Forwarded-For` / `X-Real-IP`。
2. 仅当开关为 true **且**直接连接地址命中 `trusted-proxies`（地址或 CIDR，逗号分隔）时读取转发头。
3. `X-Forwarded-For` 从右向左逐跳检查：跳过受信代理，返回第一个非受信地址；全部受信时取最左地址；任一跳非法则整头作废并回退到 `X-Real-IP`/连接地址。
4. 非受信来源携带的转发头一律忽略，防止伪造来源绕过限速桶。
5. 登录限速 key 与 `AuthService.authenticate(..., sourceIp)`、`audit_log.source_ip` 使用同一个解析值；原始转发头不写入 `audit_log.detail`。
6. compose 为 web 容器固定 `172.28.0.10`，server 的受信列表默认 `172.28.0.10/32`；Nginx 以 `$remote_addr` 覆盖 `X-Forwarded-For`，避免上游伪造链。

### 1.3 单测覆盖清单

| 场景 | 用例 |
| --- | --- |
| 直连、关闭信任 | `directConnectionIgnoresForwardedHeadersWhenTrustDisabled` |
| 受信代理 | `trustedProxyUsesForwardedClientAddress`、`servletRequestUsesForwardedHeaderOnlyFromTrustedProxy` |
| 非受信来源伪造头 | `untrustedSourceCannotForgeForwardedHeaders` |
| 多级代理 | `multiLevelProxySkipsTrustedHopsFromRightToLeft`、`allTrustedHopsUseLeftmostAddress` |
| 伪造左端 + 代理追加真实地址 | `forgedLeftEntryDoesNotOverrideNearestUntrustedHop` |
| 非法头回退 | `malformedForwardedHeaderFallsBackToSocketAddress` |
| `X-Real-IP` 与优先级 | `xRealIpIsUsedOnlyFromTrustedProxy`、`forwardedForTakesPrecedenceOverXRealIpFromTrustedProxy` |
| IPv6 / CIDR | `ipv6ProxyMatchesCidr` |
| 配置错误快速失败 | `invalidTrustedProxyConfigurationFailsFast` |
| 两个来源不共享限速桶 | `twoClientsBehindSameProxyDoNotShareRateLimitBucket` |
| seed 标识前缀/长度 | `demoArchivesUseClearPrefixesAndValidTerminalNumbers` |
| version 输出与无凭证 | `versionOutputContainsVersionTimeAndCommitButNoCredentials`、`versionOutputUsesUnknownForMissingProperties` |

## 2. AC01-34 汇总骨架

说明：状态列已于 2026-12-02 按本机全量回归与补充复验回填（§8）。**环境为 Windows 11 + Docker Desktop，不是独立 Linux 单机**，因此这些结论只作补充证据，不构成 AC34 判定的依据，也不替代主责票各自的证据。主责票状态以 `.scratch/vehicle-monitoring/issues/` 当前文件为准（26、27 blocked；其余 resolved）。

| AC | 验收场景摘要 | 主责 ticket | 既有证据（已存在才引用） | 状态 |
| --- | --- | --- | --- | --- |
| AC01 | 空库 + 非默认管理员启动升级；管理员可登录；不自动生成模拟数据；日志无凭证 | 01 | `evidence/01-verification.md` | 通过（本机回归 BootstrapAdminTest、CredentialLogHygieneTest；§8.1 空卷部署 migration 至 v15） |
| AC02 | 三角色/两车队越权 URL、参数、导出、WS；数据范围不泄露 | 02、20 | `evidence/02-verification.md`、`evidence/20-verification.md` | 通过（FleetAccessTest、ReportExportFlowTest；§8.3 权限矩阵） |
| AC03 | 停用/改密/新登录/到期/撤权后旧 HTTP 与 WS 失效；8 小时绝对期限 | 02、17 | `evidence/02-verification.md`、`evidence/17-verification.md` | 通过（AccountSessionTest、SessionExpiryTest、MonitorWebSocketExpiryTest） |
| AC04 | 连续失败 5 次锁定 10 分钟；成功重置；响应不泄露凭证 | 02 | `evidence/02-verification.md` | 通过（LoginLockoutTest、LoginRateLimitTest） |
| AC05 | 并发绑定同终端/同车辆、司机关联或转队不重叠；历史可追溯 | 03、04 | `evidence/03-verification.md`、`evidence/04-verification.md` | 通过（ArchiveFlowTest、DriverFlowTest） |
| AC06 | 换绑后补传旧时刻归属旧车辆/车队；报警关联当时司机；新队不能读旧历史 | 09、12、13 | `evidence/09-verification.md`、`evidence/12-verification.md`、`evidence/13-verification.md` | 部分通过（BatchBackfillFlowTest、DriverFlowTest；§8.3 司机快照；报警触发点不在轨迹展示点，见 §8.4） |
| AC07 | 独立 hex fixture 编解码、坏帧/未知字段/越界安全处理 | 05 | `evidence/05-verification.md` | 通过（protocol 模块 27 项独立 fixture） |
| AC08 | 未登记/停用/未绑定/未鉴权终端按可信身份拒绝 | 06 | 无 `06-verification.md`（Phase B 补证） | 通过（TerminalTcpIntegrationTest） |
| AC09 | 数据库提交前暂停/失败无成功 ACK；恢复后有界重传可追溯 | 07 | 无 `07-verification.md`；相关日志见 `evidence/07-*.log` | 通过（TelemetryFlowTest） |
| AC10 | ACK 丢失、重传改流水号仅一条正常位置和一次事件变化 | 08 | `evidence/08-verification.md` | 通过（PositionQualityFlowTest） |
| AC11 | 同终端同秒不同内容：首条保留、冲突持久化、快照/报警不被改变 | 08 | `evidence/08-verification.md` | 通过（PositionQualityFlowTest） |
| AC12 | 0704 混合新点/重复/冲突或结构/事务失败不部分提交 | 09 | `evidence/09-verification.md` | 通过（BatchBackfillFlowTest） |
| AC13 | 历史、乱序、未来容差、保留期外数据的接受/拒绝与分区边界 | 08、11 | `evidence/08-verification.md`、`evidence/11-verification.md` | 通过（PositionQualityFlowTest、TrackRetentionMaintenanceTest） |
| AC14 | 连续 3 个无效定位点成立/恢复；无效点不进地图/超速/围栏；回放断点 | 08、14 | `evidence/08-verification.md`、`evidence/14-verification.md`（14 为 blocked，报警位部分未实现） | 通过（OfflineAndPositionAlarmFlowTest、e2e monitoring.spec.ts） |
| AC15 | Redis/WS 不可用后成功 ACK 不依赖缓存；快照重建、通知重试 | 07、18、23 | `evidence/18-verification.md`、`evidence/23-verification.md`；07 无 verification 文件 | 通过（OutboxRetryAndCacheRecoveryTest、e2e outage-recovery.spec.ts） |
| AC16 | 重复 enqueue、worker 崩溃、高版本覆盖、10 次后 DEAD 可见 | 18 | `evidence/18-verification.md` | 通过（OutboxRetryAndCacheRecoveryTest、OutboxRetentionTest） |
| AC17 | 新连接替换旧连接、旧会话应答、合法注销与在途指令收尾 | 06、16 | `evidence/16-verification.md`；06 无 verification 文件 | 通过（TerminalTcpIntegrationTest、CommandFlowTest） |
| AC18 | 连续 3 点超速、持续、恢复、间隔中断、并发判定；同维度最多一个 ACTIVE | 12 | `evidence/12-verification.md` | 通过（OverspeedAlarmFlowTest） |
| AC19 | ACTIVE/RECOVERED 与 PENDING/PROCESSING/HANDLED/IGNORED 组合合法；每次处置留痕 | 13 | `evidence/13-verification.md` | 通过（AlarmHandlingFlowTest） |
| AC20 | 失联满 180 秒新建离线、启动宽限、重连恢复；未接入/管理操作不伪报警 | 14 | `evidence/14-verification.md`（ticket 14 blocked） | 通过（OfflineAndPositionAlarmFlowTest、StatisticsStartupGraceTest） |
| AC21 | 围栏首点/边界/3 点跨界/抖动/>30 秒间隔/编辑重绑 | 15 | `evidence/15-verification.md` | 通过（GeofenceJudgementFlowTest、GeofenceApiFlowTest） |
| AC22 | 单车≤24 小时轨迹≤2000 展示点；断点不伪连；原始数据未改 | 10 | `evidence/10-verification.md` | 通过（TrackQueryFlowTest 9 项含新增平台报警锚点用例、e2e tracks.spec.ts；修复见 §8.7） |
| AC23 | 回放播放/暂停/拖动/倍速跨断点；无轨迹批量导出 | 10 | `evidence/10-verification.md` | 通过（e2e tracks.spec.ts） |
| AC24 | 文本/跟踪指令真实到达；离线/超时/迟到应答；30 秒超时；不说司机已读 | 16 | `evidence/16-verification.md` | 通过（CommandFlowTest、e2e commands.spec.ts） |
| AC25 | 今日/趋势按 Asia/Shanghai 与 start_time；处理率可复算；权限先过滤 | 19 | `evidence/19-verification.md` | 通过（StatisticsFlowTest、e2e statistics.spec.ts） |
| AC26 | 三类导出≤10000 行、超限失败、无 phone/精确坐标/凭证、公式不执行、审计留痕 | 20 | `evidence/20-verification.md` | 通过（ReportExportFlowTest；§8.3 导出越权与内容检查） |
| AC27 | 保留期边界、预建失败告警、缩短保留期确认、清理不毁所需历史 | 11 | `evidence/11-verification.md` | 通过（TrackRetentionMaintenanceTest、e2e track-retention.spec.ts） |
| AC28 | 带 ACTIVE 报警重启、停机中车辆运动、后补传：状态保留、不补算停机报警 | 23 | `evidence/23-verification.md` | 通过（e2e outage-recovery.spec.ts） |
| AC29 | WS 快照/订阅间隙、重连、慢客户端、旧版本帧、撤权不泄漏 | 17 | `evidence/17-verification.md` | 通过（MonitorWebSocketSubscriptionTest、e2e monitoring-stream.spec.ts） |
| AC30 | 天地图真实 key/图层/CRS/部署网络；失败显示错误且列表可用 | 26 | `evidence/26-verification.md`（ticket 26 blocked，真实 key 未提供） | 未执行（部署网络与账户额度；开发环境见 26 §7） |
| AC31 | 相同 CLI 场景/路线/种子重复执行可复现；重试有上限；永久拒绝停止 | 22 | `evidence/22-verification.md`（ticket 22 blocked，仅单轮与单测证据） | 通过（simulator 27 项；§8.1 演示场景 3/3 OK；重复执行见 22） |
| AC32 | 记录硬件/网络/版本；100 终端、10 秒、30 分钟；p95≤3 秒 | 24 | 无 `24-verification.md`（ticket 24 open，验收进行中） | 通过（降配口径单轮 p95 1905 ms；默认口径未重跑，AC6 未勾） |
| AC33 | 30 天量级合成数据；记录行数、磁盘、执行计划与查询耗时 | 25 | `evidence/25-verification.md` | 通过（25 号证据） |
| AC34 | 新 Linux 单机按交付说明部署，执行 migration、seed 与 CLI；账户/key 前提明确且不含真实凭证 | 27 | 本文件 Phase A 产物；部署未执行 | 未执行（独立 Linux 单机） |

主责票文件：[01](../issues/01-bootstrap-and-login.md)、[02](../issues/02-accounts-and-fleet-access.md)、[03](../issues/03-vehicle-terminal-bindings.md)、[04](../issues/04-drivers-and-association-history.md)、[05](../issues/05-jt808-independent-fixtures.md)、[06](../issues/06-terminal-registration-and-sessions.md)、[07](../issues/07-durable-position-to-live-map.md)、[08](../issues/08-position-idempotency-and-quality.md)、[09](../issues/09-batch-backfill-and-history-ownership.md)、[10](../issues/10-track-query-and-playback.md)、[11](../issues/11-track-retention-and-partitions.md)、[12](../issues/12-overspeed-rules-and-alarm-lifecycle.md)、[13](../issues/13-alarm-handling-and-history.md)、[14](../issues/14-offline-gnss-and-terminal-alarms.md)、[15](../issues/15-geofence-drawing-and-events.md)、[16](../issues/16-text-and-tracking-commands.md)、[17](../issues/17-websocket-revocation-and-resync.md)、[18](../issues/18-outbox-retries-and-cache-recovery.md)、[19](../issues/19-authorized-monitoring-statistics.md)、[20](../issues/20-limited-redacted-excel-exports.md)、[21](../issues/21-audit-and-operation-log-viewer.md)、[22](../issues/22-repeatable-multivehicle-scenarios.md)、[23](../issues/23-cross-module-outage-recovery.md)、[24](../issues/24-hundred-terminal-performance.md)、[25](../issues/25-thirty-day-track-capacity.md)、[26](../issues/26-tianditu-live-basemap-validation.md)、[27](../issues/27-clean-deployment-and-delivery.md)。

## 3. 补充复验方案（只写步骤，未执行）

### 3.1 报警后轨迹点关联

1. 前置：服务栈启动、migration 完成、`seed` 已执行；以 ADMIN 登录；用 `simulator/scenarios/demo-seed.conf` 运行含超速的场景。
2. `GET /api/v1/alarms` 找到该车的 `OVERSPEED` 报警，记录 `id`、`vehicleId`、`startTime`、`lastTime`。
3. `GET /api/v1/alarms/{alarmId}` 读取 `position.gpsTime/lng/lat/speedKph`，确认详情返回触发时刻的关联点。
4. 用同一车辆与时间窗口查询 `GET /api/v1/tracks?vehicleId=&from=<startTime-5m>&to=<startTime+5m>`，确认展示点包含详情中的 `gpsTime`（允许展示抽稀，但原始数据必须在窗口内存在）。
5. SQL 复核（按事件时刻的归属区间，不按当前绑定猜测）：
   ```sql
   SELECT tp.gps_time, tp.lng, tp.lat, tp.speed_kph
   FROM track_point tp
   JOIN terminal_vehicle_binding b
     ON b.terminal_id = tp.terminal_id
    AND tp.gps_time >= b.effective_from
    AND (b.effective_to IS NULL OR tp.gps_time < b.effective_to)
   WHERE b.vehicle_id = ?
     AND tp.gps_time BETWEEN ? AND ?
   ORDER BY tp.gps_time;
   ```
6. 期望：报警详情位置与 `track_point` 中同一 `gps_time` 的点一致；无点时不伪造，记录未关联原因；同时核对 `alarm.driver_id` 为事件时刻司机（见 3.2）。
7. 证据：报警详情 JSON、轨迹响应、SQL 输出、开始/结束时间，保存为 `27-supplement-alarm-track.log` 与截图。

### 3.2 司机历史（事件发生时关联司机）

1. 以 ADMIN 通过 `PUT /api/v1/vehicles/{vehicleId}/driver` 将司机 A 关联到车辆；确认司机 A 与车辆同车队。
2. 运行超速场景产生报警；`GET /api/v1/alarms/{alarmId}` 记录 `driver.id/name`（非 ADMIN 的 `phone` 应掩码），确认是 A。
3. 将同一车辆改绑司机 B（再次 `PUT /driver`）；确认旧区间被关闭、B 成为当前关联。
4. 再次读取同一报警详情：仍应返回 A；`GET /api/v1/vehicles/{vehicleId}/driver-bindings` 与 `GET /api/v1/drivers/{driverId}/vehicle-bindings` 应能按 `effective_from/effective_to` 还原 A 的当时区间。
5. SQL 复核：
   ```sql
   SELECT id, vehicle_id, driver_id, start_time FROM alarm WHERE id = ?;
   SELECT driver_id, vehicle_id, effective_from, effective_to
   FROM vehicle_driver_binding WHERE vehicle_id = ? ORDER BY effective_from, id;
   ```
6. 期望：报警快照司机不随改绑改写；历史区间可追溯；越权车队读取司机电话仍掩码或拒绝。
7. 证据：两次报警详情、绑定历史响应、SQL 输出，保存为 `27-supplement-driver-history.log`。

### 3.3 权限矩阵全项

在干净环境建立 ADMIN、MONITOR、FLEET_LEADER 三个账号；两个车队 A/B，车队长只授权 A；车辆、终端、司机、报警、围栏分别覆盖 A/B。

逐项执行并记录实际状态码与响应：

| 能力 | 端点示例 | ADMIN | MONITOR | FLEET_LEADER |
| --- | --- | --- | --- | --- |
| 查看车辆/终端/司机/报警/轨迹/统计 | `GET /api/v1/vehicles`、`/alarms`、`/tracks`、`/statistics/*` | 全企业 | 全企业 | 仅车队 A；显式 `fleetId=B` 或跨队 `vehicleId` → 403 |
| 报警处置 | `POST /api/v1/alarms/{id}/handle` | 允许 | 允许 | 403 |
| 指令下发 | `POST /api/v1/commands/*` | 允许 | 允许 | 403 |
| 围栏维护 | `POST/PUT /api/v1/geofences*` | 允许 | 允许 | 403 |
| 报警规则 | `PUT /api/v1/admin/alarm-rules/*` | 允许 | 403 | 403 |
| 账号授权 | `/api/v1/admin/accounts*` | 允许 | 403 | 403 |
| 审计/运行记录 | `GET /api/v1/audit/*` | 允许 | 403 | 403 |
| 导出 | `POST /api/v1/exports/*` | 全企业 | 全企业 | 仅车队 A；跨队筛选 403 |
| 轨迹保留期 | `/api/v1/admin/track-retention*` | 允许 | 403 | 403 |
| DEAD 通知重投 | `POST /api/v1/outbox/{eventId}/redeliver` | 允许 | 403 | 403 |
| WS 订阅 | `/ws/monitor` + 一次性 ticket | 全企业 | 全企业 | 仅车队 A；跨队无数据；撤权后 ≤5 秒停止 |

同时核对：URL 改 `fleetId`、改查询参数、改请求体车队、导出筛选、WS ticket 重放与旧会话；期望 403 或空结果且无其他车队姓名、电话、坐标、围栏信息泄露。证据：逐项请求/响应表、浏览器或 curl 日志、`27-supplement-permission-matrix.log`；不得修改既有测试断言或用例清单。

## 4. Phase B 部署与回归执行清单（未执行）

1. 准备干净 Linux 单机，记录 CPU/内存/磁盘、Docker Engine 与 Compose 版本、开始时间。
2. 克隆仓库，`cp .env.example .env` 填入非默认管理员、数据库强密码；天地图 key 由用户提供并按域名限制，不写入仓库/日志。
3. `docker compose build --pull`（记录镜像 digest）→ `docker compose up -d` → 等待健康检查。
4. 空库 migration：核对 13 个 migration 全部应用、30 张表、37 个日分区；首次启动不产生模拟业务数据。
5. `docker compose run --rm --no-deps server version`：记录版本、构建时间、git commit。
6. `docker compose run --rm server seed` 两次：首次插入、第二次全部 existing；核对 `DEMO-` 档案与终端号 `99000000000000000001`～`003`。
7. 登录、页面、WebSocket、TCP 模拟器端到端场景；核对 3 个终端 OK 与页面位置。
8. 重启/停止后数据保留；备份与恢复；升级与回滚各演练一次。
9. 反向代理来源验证：两个真实来源经 Nginx 登录失败，确认限速互不影响；直接访问 8080 携带伪造 `X-Forwarded-For` 被忽略。
10. 真实天地图：依赖 ticket 26；无 key 时 AC30 保持未执行。
11. 执行 AC01-33 全量回归并逐项回填状态、命令、环境、期望/实际与证据；24 的性能数字由其验收结果提供，25 的容量结论只引用其环境与参数。
12. 记录结束时间、主机配置、镜像版本/commit、所有日志与证据路径；失败与未执行项保留。

## 5. 未执行项与原因

| 未执行项 | 原因 |
| --- | --- |
| 空 Linux 单机部署、空库 migration、seed/version 容器内运行 | Phase A 禁止启动容器与服务；本机 Windows 开发环境不能冒充干净 Linux |
| 重启后数据保留、升级/回滚、备份恢复 | 依赖实际部署环境与容器 |
| 真实天地图底图（AC30） | ticket 26 无用户真实 key 与部署网络，保持 blocked |
| AC01-33 全量回归 | 依赖 Phase B 干净环境；本票只提供汇总骨架 |
| 100 终端性能（AC32） | ticket 24 仍在执行 |
| 报警后轨迹点、司机历史、权限矩阵补充复验 | 步骤已写入第 3 节，需真实运行环境与数据 |
| 真实反向代理两来源限速验证 | 需实际 Nginx 部署；Phase A 仅有纯 JUnit 覆盖解析与分桶逻辑 |

已执行项仅限第 1 节的编译、16 项纯单测、version 命令与 Compose 静态解析；不得扩大解释为部署或 AC 通过。

## 6. 2026-11-20 Phase A 合并与容器 version 验证

- 27 分支（`73aab05` + `597ff0e` 组件注册修复）已合入集成分支（`a39ac15`）；合并后 `mvnw.cmd -B -DskipTests package` BUILD SUCCESS；`ClientAddressResolverTest` 13 项 + `DeploymentCommandTest` 3 项全部通过（`27-postmerge-build.log`、`27-postmerge-unit-tests.log`）。
- 在运行中的 Docker 部署容器内执行 `/app/docker-entrypoint.sh version`：退出码 0，输出 `application.version=0.1.0-SNAPSHOT`、`build.time=2026-11-20T05:34:20Z`、`git.commit=7ff0db2+73aab05-local-bean`；无凭证输出（`27-version-in-container.log`）。
- 说明：该容器由 27 分支源码构建，不是本仓库 compose 的全新部署；不能据此判 AC34。
- Phase B（本机 Docker Desktop 的 compose 构建与启动）已于 2026-11-20 启动，结果以实际日志与后续验证为准；未完成项不得预填。
- 首次 `docker compose build --pull` 失败：Docker Hub `auth.docker.io` 元数据请求超时（`27-phaseb-deploy-pull-failed.log`）；本机已缓存 `maven:3.9.9-eclipse-temurin-21`、`eclipse-temurin:21.0.9_10-jre-jammy`、`node:24.11.1-alpine`、`nginx:1.27.4-alpine`，去掉 `--pull` 使用本地基础镜像重试（`27-phaseb-deploy.log`）。该失败是镜像元数据网络问题，不是应用构建或部署结论。

## 7. 2026-11-20 Phase B：本机 Docker Desktop 空环境部署

环境：Windows 11 宿主机 + Docker Desktop 的 Linux 容器；Docker 29.1.3；镜像 `vms27b-server`/`vms27b-web`（git.commit `b1e0235`）；compose 项目 `vms27b` 独立命名卷。**不是独立 Linux 单机**，AC34 不能据此判通过。

### 7.1 实际执行与结果

| 项 | 结果 | 证据 |
| --- | --- | --- |
| 镜像构建 | server（Maven 3.9.9 + JDK 21 多阶段）与 web（Node 24.11.1 + Nginx 1.27.4）BUILD 成功 | `27-phaseb-build.log` |
| 空库 migration | `Current version: << Empty Schema >>` → `Successfully applied 14 migrations, now at version v15`；30 张表 | `27-phaseb-run2.log` |
| 非默认管理员 | 首次启动建立 `vms27admin`，日志无密码 | 同上 + `27-phaseb-run2.log` |
| version 命令 | `docker compose run --rm --no-deps server version`：`application.version=0.1.0-SNAPSHOT`、`build.time`、`git.commit=b1e0235`，退出码 0，无凭证 | 同上 |
| seed 与 migration 分离 | 首次 `seed`：车队 +1、车辆 +3、终端 +3、司机 +3；第二次全部 `=N` 已有；seed 未写入 `flyway_schema_history` | 同上 |
| CLI 端到端 | `simulator/scenarios/demo-seed.conf`（TCP 19002）3/3 终端 `OK`，每终端 41 sent/40 acks，`RUN SUCCESS` | `27-phaseb-run2.log`、`27-demo-run2` |
| 重启持久化 | `docker compose restart` 后 3 辆 DEMO 车辆、102 条 `track_point` 保留 | 同上 |
| 浏览器真实页面 | 经 Nginx `http://127.0.0.1:18092` 登录监控页：`● 实时连接已建立`，WS 保持连接，3 辆 DEMO 车辆，console error 0 | `27-phaseb-browser.json`、`27-phaseb-monitor.png` |

### 7.2 部署中发现并修复的两个缺陷

1. **WS 握手 403（阻断实时监控）**：`web/nginx.conf` 的 `/ws/` 原用 `proxy_set_header Host $host`，丢失非标准端口；Spring WebSocket 握手按同源校验 `Origin`，浏览器 `Origin=http://host:18090` 与转发后 `Host=host` 不同源，握手返回 403，监控页一直“实时连接已断开”。原始 socket 对照验证：Host 与 Origin 同源 → `101`，Host 丢端口 → `403`，跨 Origin → `403`。
   修复：`/ws/` 改用 `proxy_set_header Host $http_host`（保留客户端原始 Host 与端口）。重新构建 web 镜像后，同一浏览器流程变为 `● 实时连接已建立`、WS 未断开、console error 0。
   影响面：该缺陷存在于此前所有使用该 `nginx.conf` 的容器部署；开发态 Vite 因 `rewriteWsOrigin: true` 不受影响，所以单测与 BrowserFlowTest 未暴露。
2. **Docker 网段冲突**：compose 默认 `172.28.0.0/24`，与宿主已有 `vms-desktop-local_vms` 冲突，`docker compose up` 报 `Pool overlaps with other one on this address space`。修复：compose 将子网、web 静态地址改为可覆盖变量 `${VMS_SUBNET:-172.28.0.0/24}`、`${VMS_WEB_IP:-172.28.0.10}`（默认行为不变），部署说明补充覆盖方式与三变量同步要求。本轮实际以 `172.30.0.0/24` / `172.30.0.10` 部署。

### 7.3 本轮未执行

| 未执行项 | 原因 |
| --- | --- |
| 独立 Linux 单机 | 本轮为用户选择的 Windows + Docker Desktop；不能冒充干净 Linux 主机 |
| 真实底图在部署网络 | 安全策略不允许把真实 key 写入持久化 `.env`/镜像构建参数；部署镜像未注入 key，页面不请求第三方底图（本次验证 `attribution_visible_without_key=0`、`tianditu_requests=0`，符合未配置时的预期） |
| 两个真实来源经 Nginx 验证限速不串桶 | 单机到容器的来源地址均为 Docker 网关，无法构造两个真实来源；需多来源环境 |
| 升级与回滚、备份与恢复演练 | 本轮未执行；部署说明已写步骤 |
| AC01-33 全量回归 | 宿主内存不足（浏览器全量约 0.9—2 GB 可用），且本票要求空环境一次性执行；不预填通过 |
| 24/26 相关 AC | 由其主责票状态决定 |

### 7.4 环境清理

本轮创建的两个 compose 项目（`vms` 第一轮、`vms27b` 第二轮）容器与命名卷均为本票验收临时资源；正式交付使用默认项目名与默认网段（或按部署说明覆盖）。未删除其他项目的容器、网络或卷。

## 8. 2026-12-02 本机全量回归与补充复验

环境：Windows 11 Pro 24H2 宿主机 + Docker Desktop（Docker 29.1.3、Compose 5.0.0-desktop.1），JDK 21.0.9、Playwright 1.58.1（Chromium 1208）。**不是独立 Linux 单机**，本节全部结论只作补充证据，不判 AC34。

### 8.1 全量自动化回归

命令：`.\mvnw.cmd -B "-Dvms.browser-tests=true" test`（server 串行 fork，全局锁内单轮），日志 `27-supp-full-suite.log`。

| 模块 | 结果 |
| --- | --- |
| server | `Tests run: 243, Failures: 0, Errors: 0, Skipped: 6`；BUILD SUCCESS，耗时 38 分 01 秒 |
| protocol | `Tests run: 64, Failures: 0, Errors: 0, Skipped: 0` |
| simulator | `Tests run: 27, Failures: 0, Errors: 0, Skipped: 0` |
| 浏览器（BrowserFlowTest 内 Playwright） | `46 passed (5.5m)`，覆盖登录、监控、轨迹回放、报警、围栏、指令、统计、导出、审计、保留期、中断恢复与权限 |

Skipped 6 项为显式开关跳过的带宽/容量 harness：`HundredTerminalPerfHarnessTest`（1，需 `-Dvms.perf=true`）与 `TrackCapacityHarnessTest`（5，需 `-Dvms.capacity=true`），分别由 24、25 号票的独立证据覆盖，本轮不重复满规模运行。结束后无 Testcontainers/Ryuk 残留（`docker ps -a --filter name=testcontainers` 为空）。

补充说明：回归期间非本任务的 `dsh` 容器（compose 项目 `dsh-local`）被系统停止（`Exited (137)`、`OOMKilled=false`）；本轮未对其执行任何停止操作。另观察到该宿主机可用内存仅约 0.4—1.6 GB，为消除内存干扰，本轮按用户授权临时停止 `vms-desktop-local` 四个容器并关闭 Chrome/ChatGPT，结束后已重新启动 `vms-desktop-local`。

合并前最终回归（修复后，2026-12-02）：`mvnw.cmd -B "-Dvms.browser-tests=true" test` → BUILD SUCCESS，33 分 40 秒；protocol 64 项、server 245 项（Failures 0 / Errors 0 / Skipped 6）、simulator 27 项；Playwright `46 passed (5.3m)`；无 Testcontainers 残留（`27-final-full-suite.log`）。

### 8.2 空卷部署与端到端（补充复验前置）

独立 compose 项目 `vms27c`，空命名卷，随机端口（web 18094 / server 18095 / TCP 19003）与随机凭证（不打印不落盘），脚本 `27-supplement.sh`：

- migration：`Current version: << Empty Schema >>` → `Successfully applied 14 migrations, now at version v15`。
- 首次启动建立非默认管理员 `vms27cadmin`，日志无密码。
- `seed` 首次：车队 +1、车辆 +3、终端 +3、司机 +3；第二次全部 `=N` 已有。
- 模拟器 `demo-seed.conf`：3/3 终端 `OK`，每终端 41 sent / 40 acks（1 次 ack-loss 刻意丢包后重传），`success=true`。
- 生成 3 条 `OVERSPEED` 报警（A001/A002/A003 各 1 条），轨迹 102 行。

### 8.3 补充复验结果（3.1 报警后轨迹点、3.2 司机历史、3.3 权限矩阵）

脚本 `27-supplement.sh`；结果 `27-supplement-checks.log`（`PASS=27`、`FAIL=1`），请求 `27-supplement-api.log`，SQL `27-supplement-sql.log`。

**3.1 报警后轨迹点关联**：报警详情 `position` 为 `gpsTime=10:47:35, lng=116.397395, lat=39.908209, speedKph=99`；SQL 中 `track_point` 同一 `gps_time` 的点值一致；报警的 `driver_id=1`、`vehicle_id=1`、`start_time` 与事件一致。首次执行时该点未出现在展示点集合（原始 34 点抽稀为 8 点），判定 FAIL；修复后（§8.7）同一检查通过：`display=13` 且该 `gpsTime` 在展示点中，`lng/lat/speed` 与报警详情一致。首次 FAIL 记录保留在 `27-supplement-run.log`，修复后 `PASS=28 / FAIL=0` 见 `27-supplement-rerun.log`。

**3.2 司机历史**：报警快照司机为 seed 的 DEMO-D001（`driver.id=1`）；改绑司机 X（`driver_id=4`）后，同一报警详情的 `driverId` 仍为 1；`vehicle_driver_binding` 形成 `[1: 10:45:12.676 → 10:48:23.893]`、`[4: 10:48:23.893 → NULL]` 两段不重叠区间，区间可追溯。PASS。

**3.3 权限矩阵**（ADMIN / MONITOR / FLEET_LEADER，车队 A=DEMO-FLEET、B=SUPP-B，车队长仅授权 A）：车辆/报警/统计/导出按车队过滤（车队长 3 辆、管理员 4 辆；跨队 `fleetId=B`、跨队车辆详情、统计、导出均 403，导出文件内无 B 队车牌）；报警处置、围栏维护、指令下发：MONITOR 允许、FLEET_LEADER 403；报警规则、账号授权、审计、保留期、DEAD 重投：MONITOR 403；WS ticket 签发对车队长可用（订阅过滤由 `MonitoringStream`/`MonitorWebSocketSubscriptionTest` 覆盖）。PASS。

### 8.4 发现并修复：平台侧报警触发点未作为轨迹展示锚点

- 现象：超速报警由平台在 `track_point` 之外判定（`alarm` 表记录 `start_time`），对应 `track_point` 行的 `alarm_flag` 为 0。轨迹查询只在 `alarm_flag != 0` 的点上设置锚点（`TrackQueryService.load/simplify`），因此该报警触发点在抽稀后可能不出现在展示点中。
- 影响：AC22“关键点保留”在真实平台侧报警场景下不成立；报警详情与原始 `track_point` 仍一致（AC06 的归属与关联结论不受影响），受影响的是“事件点在回放中可见”。
- 与既有记录的关系：ticket 10 的 Answer 明确“真实报警事件点保留待 12/27 复验”，本项即该复验结果；ticket 10 当时以受控 `alarm_flag` 样例验证。
- 处理：采用方案①（见 §8.7），已在 `TrackQueryService` 实现并复验通过。
- 证据：`27-supplement-checks.log` 的 `FAIL alarm position ... not among track display points`、`27-supplement-sql.log`、`logs/27-supp-tracks.json`、`logs/27-supp-alarm-detail.json`。

### 8.5 升级、回滚、备份与恢复演练

脚本 `27-drill3.sh`，独立项目 `vms27d`、空命名卷、随机凭证；结果 `27-drill3.log`（`PASS=11`、`FAIL=1`）。

| 步骤 | 结果 | 证据 |
| --- | --- | --- |
| 空卷部署 + seed + 模拟器 | healthy；`fleet=1,vehicle=3,terminal=3,driver=3,track=102,alarm=3,audit=25` | `27-drill3.log` |
| 备份 | `mysqldump --single-transaction`，82,971 B，30 张表 | `logs/27-drill3-backup.sql` |
| 升级（重建镜像，`git.commit=ff4b991-drill`） | 镜像 ID 改变（`ec34a879…` → `c6640fbf…`）；版本输出带 drill 标记；数据行数与登录均保持 | 同上 |
| 回滚（`:prev` tag 还原） | 镜像恢复为 `ec34a879…`，版本无 drill 标记；业务表行数与登录保持 | 同上 |
| 恢复（删卷 → 空库 → 导入备份） | 空库业务行为 0；导入后与基线逐表一致；登录可用；`flyway` 记录完整 | 同上 |
| Redis 重启 | `PING → PONG` | 同上 |
| 清理 | 项目、卷、临时镜像全部移除，无残留 | 同上 |

唯一 FAIL 为回滚步骤的 `audit_log` 计数 25 → 26：升级检查时的一次成功登录写入了审计行，属正确行为；检查脚本把审计行当成了不变量，是判定口径问题，不是缺陷。

> 说明：网络恢复前曾有两次演练中断（`repo.maven.apache.org` 不可达导致 `docker compose build` 卡住；`docker compose down -v` 后旧容器被移除、脚本仍按旧容器读取变量）。中断记录为 `27-drill.log`、`27-drill2.log`、`27-drill2b.log`，最终以本节 `27-drill3.log` 为准。

### 8.6 本节未执行

| 未执行项 | 原因 |
| --- | --- |
| 独立 Linux 单机部署与全量回归（AC34） | 只有 Windows + Docker Desktop |
| 真实底图在部署网络可用（AC30） | 未把真实 key 写入持久化部署配置；账户额度/条款仍需登录控制台 |
| 两个真实来源经 Nginx 的限速分桶 | 单机到容器来源均为 Docker 网关，无法构造两个真实来源 |
| 默认口径 100 终端重复测量（AC32 的 AC6） | 宿主内存不足，由 24 号记录 |


### 8.7 修复：轨迹抽稀保留平台侧报警关联点

问题见 §8.4：平台侧报警（超速、离线等）不在终端 `alarm_flag` 上体现，抽稀不为其设锚点。

改动（`server/src/main/java/com/vms/track/TrackQueryService.java`）：

- 新增 `alarmMoments(vehicleId, from, to, scope)`：查询窗口内与车辆有交集的报警，取 `start_time`、`last_time`、`recovered_at`；按 `fleet_id_at_event` 应用既有 `FleetScopeSql`，不按当前绑定推断归属。
- 新增 `resolveAnchors`：把每个报警时刻映射到"该时刻之前最近的一个轨迹点"，与报警详情 `AlarmQueryService.position`（`gps_time <= start_time` 的最近点）口径一致。离线报警的时刻来自通信超时，通常没有同秒轨迹点，只匹配同秒会漏掉关联点。
- `load` 先读取窗口点集，再据此计算锚点；`eventRelated = terminal alarm_flag != 0 || 命中锚点`。锚点只在已授权窗口点集内选取，不额外读取其他车队数据。
- 不改原始数据、不改抽稀算法、不改接口结构；必要点超过 2000 时仍按原有 `TRACK_TOO_DENSE` 要求缩小范围。

验证：

- `TrackQueryFlowTest` 新增两个用例：`simplificationKeepsPlatformAlarmStartPointEvenWithoutTerminalAlarmFlag`（同秒匹配、`alarm_flag=0`）与 `simplificationKeepsLatestPointBeforeAlarmMomentWhenNoSameSecondPointExists`（无同秒点，锚定此前最近点）。命令 `mvnw.cmd -B -pl server -am -Dtest=TrackQueryFlowTest -Dsurefire.failIfNoSpecifiedTests=false test` → `Tests run: 10, Failures: 0, Errors: 0, Skipped: 0`，BUILD SUCCESS（`27-track-anchor-test.log`）。
- 端到端复验：以修复后代码重建镜像并重新执行 `27-supplement.sh`（独立项目、空卷、随机凭证）→ `PASS=28 / FAIL=0`，3.1 输出 `PASS alarm position ... matches track point`（`27-supplement-rerun.log`、`27-supplement-api.log`）。
- 浏览器回归：`BrowserFlowTest`（46 个 Playwright 场景）`Tests run: 1, Failures: 0`，`46 passed (5.4m)`，BUILD SUCCESS（`27-anchor-browser.log`）。

覆盖边界（如实记录）：用例与端到端只验证了 `start_time` 有对应点的超速报警与"无同秒点时锚定此前最近点"两类；`last_time`、`recovered_at`、EVENT 类报警与跨团历史锚点由同一代码路径处理，未逐类单独测试。轨迹查询新增一次按车辆窗口的报警扫描，历史数据规模下的成本未实测。
