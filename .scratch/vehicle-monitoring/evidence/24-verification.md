# 任务 24 验证记录：100 终端性能验收（降配口径单轮完整通过）

> **结论（2026-11-25）**：修复 harness 一处断言误判后，降配口径（MySQL 768 MiB / buffer pool 384M / Redis 128 MiB / 中止线 0.6 GB）**单轮完整跑满 30 分钟并通过全部 harness 断言**：100 终端 × 10 秒 × 30 分钟，18,000 位置点全部成功持久且无重复，稳态接收至浏览器渲染 **p95 = 1905 ms ≤ 3000 ms**。
>
> **必须保留的限制**：①该轮为**降配口径**，不代表默认部署配置，不得写入论文作为性能达标证据；②**仅完成 1 轮**，未满足 ticket Validation 的“重复测量”要求；③默认口径在本机实测两次不可行（见下）。

> **降配声明（必读）**：本轮按用户明确授权在**降低内存配置**下执行：MySQL 容器 1536→**768 MiB**、`innodb-buffer-pool-size` 768M→**384M**、Redis 256→**128 MiB**、Surefire JVM `-Xmx` 512m→**384m**。该轮于 2026-11-19 14:36:15 启动，14:38:42 被 harness 的运行期 0.6 GB 内存守卫**主动中止**（非 OS 看门狗 kill）。**未产生 30 分钟完整测量、p95、两段延迟、对账或缺失帧数据**。降配下的任何数字都**不代表默认部署配置的产品性能**，不得写入论文作为性能达标证据。且仅发起单轮，**未满足 AC 的重复测量要求**。

状态：**受阻（blocked）**。本轮完成了降配配置、构建与真实启动，但宿主可用内存在启动后 1.5 分钟内跌至 0.6 GB 以下，harness 主动中止；未产生可判定的验收结果。

## 结论摘要

| 项 | 结果 |
|---|---|
| 单轮状态 | **已启动，14:38:42 主动中止**（harness 运行期守卫；非 OS kill） |
| 中止读数 | harness `checkRuntimeGuards` 读到可用内存 **514,621,440 B（0.514 GB，十进制；守卫阈值 600,000,000 B）** |
| 30 分钟完整运行 | **未产生**（scenario_start 14:37:12.195 → 中止 14:38:42，约 90 s） |
| p95 / 两段延迟 | **未产生**（无 `frames.json`，浏览器在写帧前被停止） |
| 发送/ACK 对账 | **未执行**（未到达 `analyseDatabase`；MySQL 容器已由 Ryuk 回收）；18,000 仅为理论对照 |
| 部分原始数据（非验收） | send 1,148 行 = POSITION 848 + REGISTER/AUTH/HEARTBEAT 各 100；ack 1,148 行全部 `ACK_SUCCESS`、`result=0`；全部 `attempt=1`，位置重传 0 |
| 失败/重传 | 部分运行无协议失败/重传；唯一失败为内存守卫中止，已如实记录、不计入成功 |
| 构建 | `mvnw.cmd -B -f <worktree>\pom.xml -DskipTests package` 两次 BUILD SUCCESS（27.5 s、19.5 s） |
| 默认 Playwright | `46 tests in 15 files`（未变） |
| migration / 产品代码 | 本轮**无** migration、**无**产品代码改动；gap lock 修复为既有成果，保持不动 |
| 容器/进程回收 | `docker ps -a --filter name=testcontainers` 为空；本轮 MySQL/Redis/Ryuk 已回收；无遗留 java/node/vite；他人容器未动 |

## 降配项清单（本轮实际值）

| 项 | 默认值 | 本轮值 | 实际证据 |
|---|---|---|---|
| MySQL `withMemory` | 1536 MiB | **768 MiB** | `env.mysql.container_limits=memory=768MiB nanoCpus=2.0，…用户授权降配（默认 1536MiB）` |
| MySQL `--innodb-buffer-pool-size` | 768M | **384M** | `env.mysql.container_command=…--innodb-buffer-pool-size=384M…`；`env.mysql.innodb_buffer_pool_size=402653184` |
| Redis `withMemory` | 256 MiB | **128 MiB** | `env.redis.container_limits=memory=128MiB nanoCpus=0.5，…用户授权降配（默认 256MiB）` |
| Surefire JVM `-Xmx` | 512m | **384m** | `env.jvm.args=[-Xmx384m]`；实际配置位置为 `server/pom.xml` 的 `<argLine>`（不在 `PerfContainers.java`） |

其余 MySQL 参数保持不变：`--skip-log-bin --innodb-flush-log-at-trx-commit=2 --innodb-log-buffer-size=64M --innodb-doublewrite=OFF --max-connections=100 --performance-schema=OFF`；`vms.monitor.publish-interval-ms=2000` 为默认值，未覆盖。

harness 中同步写入了 `env.perf.memory_downscale`，明确记录本轮降配与“不代表默认部署配置”的限制；运行期主动中止线由 0.8 GB 放宽到用户本轮授权的 **0.6 GB**（`LOW_MEMORY_ABORT_BYTES=600_000_000L`），该守卫在本轮实际触发。

## 基线与范围

| 项目 | 值 |
|---|---|
| 分支 | `feat/ticket-24-hundred-terminal-perf` |
| worktree | `C:\Users\YuanS\Documents\paper\ja\vehicle-monitoring-system\.claude\worktrees\agent-ab1377cbd6ba02a0f` |
| 起点 HEAD | `d4106c3`（`docs: 完成任务24启动前内存观察证据`） |
| 集成分支 | `integration/tickets-08-27` tip `3ed52f2`，已核验为 HEAD 祖先 |
| 范围依据 | ticket 24、spec AC32/US89（次：US90）、`docs/design/系统设计方案.md` 性能目标节 |

## 启动门槛与内存曲线

用户本轮门槛：启动前 `FreePhysicalMemory` ≥ 2.0 GB 即可启动；运行中 < 0.6 GB 主动中止。

- 14:31:30 读到 **2.03 GB** 的瞬时峰值；26 秒后（14:31:56）回落至 **1.72 GB**，按门槛**未在该时刻启动**。
- 14:32:41 起由门槛启动器每 15 s 采样，持续在 0.6–1.2 GB；14:36:15 读到 **2.05 GB**，达到门槛后经全局锁启动。
- 14:36:22 外部采样 **2.01 GB**；随后容器、Spring Boot、Vite、Chromium 与 simulator 相继启动，可用内存快速下降：
  - 14:37:24 外部采样 **0.33 GB**（本轮运行期最低点）；
  - 14:37:42 harness 守卫 **829,775,872 B（0.83 GB，十进制）**，记录 `PERF_MEMORY_WARNING`；
  - 14:38:25 外部采样 **0.45 GB**；
  - 14:38:42 harness 守卫 **514,621,440 B（0.514 GB，十进制）< 0.6 GB**，抛出 `IllegalStateException` 并主动停止本轮；
  - 14:39:27（中止后，本轮容器已回收）外部采样回升至 **1.15 GB**。

外部 60 s 内存采样（`evidence/logs/24-round1-memory-watch.log`，单位按用户门槛口径 `FreePhysicalMemory/1MB`）：

| 时间 | free_gb | available_gb | 说明 |
|---|---|---|---|
| 14:20:54 | 0.43 | 0.58 | 观察开始 |
| 14:21:56 | 1.19 | 1.08 | |
| 14:22:57 | 1.04 | 0.89 | |
| 14:23:59 | 0.43 | 0.47 | |
| 14:25:06 | **0.17** | 0.29 | 观察窗最低点（其他项目 `pms_redis` 刚启动） |
| 14:26:08 | 1.13 | 1.11 | |
| 14:27:09 | 0.49 | 0.51 | |
| 14:28:11 | 0.50 | 0.53 | |
| 14:29:12 | 0.55 | 0.52 | |
| 14:30:13 | 0.61 | 0.58 | |
| 14:31:15 | 1.81 | 1.77 | |
| 14:32:16 | 1.53 | 1.50 | |
| 14:33:18 | 0.74 | 0.78 | |
| 14:34:19 | 0.55 | 0.53 | |
| 14:35:21 | 0.58 | 0.56 | |
| 14:36:22 | **2.01** | 1.91 | 启动后首次采样（门槛启动器 14:36:15 读 2.05） |
| 14:37:24 | **0.33** | 0.33 | 运行期外部最低点 |
| 14:38:25 | 0.45 | 0.42 | 守卫下一分钟读 0.514 GB 并中止 |
| 14:39:27 | 1.15 | 1.16 | 中止后回升（本轮容器已回收） |

完整 15 s 门槛采样见 `24-round1-gate.log`；harness 运行期每分钟采样见 `24-round1-metrics.log` 的 `runtime.memory.free_bytes_at_*`。

## 单轮执行与中止

启动命令（经 `with-test-lock.ps1` 全局锁，后台执行，锁上限 120 分钟）：

```text
mvnw.cmd -B -f <worktree>\pom.xml -pl server -am \
  -Dtest=HundredTerminalPerfHarnessTest -Dsurefire.failIfNoSpecifiedTests=false \
  -Dvms.perf=true -Dvms.perf.round=1 test
```

时间线：

| 时间 | 事件 |
|---|---|
| 14:36:15 | 门槛通过（2.05 GB），启动 Maven |
| 14:37:02.402 | harness `run.started_at` |
| 14:37:10–14:37:12 | Spring Boot 就绪；真实登录后 `/ws/monitor` 订阅建立（`WS 订阅建立`，user=perf-admin） |
| 14:37:12.195 | simulator `scenario_start`，steady 场景开始真实 TCP 注册/鉴权/位置上报 |
| 14:37:42 | harness 内存警告（0.83 GB） |
| 14:38:42 | **内存守卫读到 0.514 GB < 0.6 GB，主动中止** |
| 14:38:46 | Maven `BUILD FAILURE`（server 模块 2:27 min；总 2:28 min） |

Surefire 记录：`HundredTerminalPerfHarnessTest.hundredTerminalSteadyLoadIsMeasuredEndToEnd`，Time elapsed 101.4 s，`IllegalStateException: 宿主可用内存低于 0.6 GB（514621440 B），主动停止本轮并保留证据`，位置 `checkRuntimeGuards:382`（由 `HundredTerminalPerfHarnessTest.java:249` 调用）。

中止过程由 harness `finally` 停止 simulator/browser/frontend 子进程；Testcontainers 由 Ryuk 回收。**不是 OS 看门狗 kill**；运行日志中 `Deadlock=0`、`OutOfMemory=0`、`Killed=0`。

## 部分原始数据（非验收，不得作为 AC 结果）

本轮 simulator 运行约 90 s，原始文件为 `evidence/logs/24-1-simulator/22-20261119-143712-205-seed20261124-{send,ack}.tsv` 与 `-manifest.txt`：

| 项 | 实际 |
|---|---|
| send 行数 | **1,148** |
| ack 行数 | **1,148** |
| POSITION（`0200`） | 848 |
| REGISTER / AUTH / HEARTBEAT | 100 / 100 / 100 |
| `attempt` 分布 | 1 → 1,148（位置重传 **0**） |
| ACK 状态 | `ACK_SUCCESS` 1,148（非成功 0，`result=0` 1,148） |
| summary TSV | **未生成**（simulator 被 harness 停止，未写 RUN SUCCESS） |
| 理论点数 | 18,000（100 × 180），**仅作理论对照，不是实测数** |

这些数字只说明降配环境下的真实 TCP 链路在 90 s 内可完成注册/鉴权/上报并收到成功 ACK；**不是 30 分钟验收数据，不参与 AC2/AC3/AC5 判定**。

## 两段延迟（未产生）

要求的接入阶段（`scenario_start` 所在秒 + 60 s）与稳态 30 分钟分段统计，本轮**均未产生**：浏览器在 `frames.json` 落盘前被停止（`frames_exists=False`），故无任何延迟样本。

| 段 | 样本数 | p50 | p90 | p95 | p99 | max |
|---|---|---|---|---|---|---|
| 接入阶段 | 未产生 | — | — | — | — | — |
| 稳态 30 分钟 | 未产生 | — | — | — | — | — |

AC4 **未判定**。既不能判定达标，也不能判定未达标；不得用本轮或前序 smoke/中止轮的数字替代。

## 对账（未执行）

harness 在 `analyseDatabase` 之前中止，未执行 `SELECT COUNT(*) FROM track_point` 与 `SELECT COUNT(DISTINCT terminal_id, gps_time) FROM track_point`；MySQL 容器已由 Ryuk 回收，事后无法补查。因此本轮**没有**唯一持久行与发送/ACK 对账结果。

- 18,000 = 100 终端 × 180 点，仍是**理论对照**，不是实测；
- 部分 send/ack 1,148/1,148 只覆盖约 90 s，且没有对应的数据库行数，不能用于对账结论。

## 浏览器缺失帧（未产生）

无 `frames.json`，无法按接入/稳态分别统计缺失帧，也无法复核“outbox 按车合并推送”。该合并推送仍是设计行为（前序 smoke 中缺失集中在接入期，稳态缺失 0），但**本轮没有可引用的缺失帧数据**。

## 失败/重传

- 部分运行：1,148 条发送全部 `attempt=1`，`ACK_SUCCESS` 1,148，非成功 ACK 0；无协议失败、无重传。
- 本轮唯一失败是**内存守卫主动中止**；已如实记录，**未计入成功**，也未计为性能失败。
- 运行日志 `Deadlock found` 0、`OutOfMemory` 0；无 OS kill。

## 逐条 AC

| AC | 要求 | 状态 | 说明/证据定位 |
|---|---|---|---|
| 1 | 记录硬件、网络、版本、配置与时钟测量方法 | **未勾选** | 本轮 metrics 已记录（见下节环境表），但运行被中止、未与一次完成的验收运行绑定；按“未执行项不得勾选”不勾 |
| 2 | 100 终端、10 s、30 min 完整运行并留原始数据 | **未勾选** | 仅运行约 90 s（14:37:12.195 → 14:38:42），无 30 分钟完整数据；部分 send/ack 见上，不构成 AC2 原始数据 |
| 3 | 唯一持久行与发送/ACK 对账，18000 仅作理论对照 | **未勾选** | 未到达 `analyseDatabase`，无 `track_point` COUNT / `COUNT(DISTINCT terminal_id, gps_time)`；18,000 仅理论 |
| 4 | 接收至浏览器应用更新 p95 ≤ 3 s，测量可复现 | **未勾选** | 无 `frames.json`、无延迟样本；未判定；且仅单轮，不满足重复测量 |
| 5 | 失败/重传逐条解释，不计入成功 | **未勾选** | 部分运行无协议失败/重传；唯一失败为内存中止，已记录且不计入成功；但缺少完整 30 分钟失败/重传统计 |
| 6 | 瓶颈修复后重跑，或明确记录未达标 | **未勾选** | gap lock 修复为既有成果，本轮为修复后的降配重跑尝试，但在 1.5 分钟被内存中止，不构成 30 分钟“修复后重跑”；p95 是否达标无法判定 |
| 7 | 不把本次结果外推为容量结论 | **未勾选** | 本轮无可用于外推的验收结果；本记录明确不作任何容量结论 |
| 8 | 原始数据、汇总与证据路径留存 | **未勾选** | 部分原始 send/ack 与 metrics 已留存并给出路径，但不是一次完整 100 终端 30 分钟运行的原始数据与汇总；按 AC2 未达成，AC8 不勾 |

## gap lock 修复与旁证

既有修复（本轮未改）：`OverspeedAlarmParticipant.candidate()` 与 `PositionInvalidAlarmParticipant.candidate()` 先无锁探测候选行，仅当行存在时 `SELECT ... FOR UPDATE`，避免对不存在的唯一键在 REPEATABLE-READ 下取 gap lock 与并发首次 INSERT 的插入意向锁互相等待；`catch (DuplicateKeyException)` 兜底保留。

旁证（**非本轮验收结果**）：2026-11-19 09:55–10:17 前序中止轮在满规模真实负载下运行 22 分 06 秒（/30 分钟，被 OS 内存看门狗 kill）：send 13,506（POSITION 13,206 + REGISTER/AUTH/HEARTBEAT 各 100），ACK 13,506 全部 `ACK_SUCCESS`，位置重传 0，`Deadlock found` 0。本轮 90 s 部分运行同样无死锁，但时长不足以构成“修复后 30 分钟重跑”的证据。

## 环境（来自本轮 `24-round1-metrics.log` 与宿主查询）

| 项 | 值 |
|---|---|
| OS | Windows 11 Pro for Workstations 10.0（构建 26300，`env.os` 记录 10.0 amd64） |
| CPU | 18 逻辑处理器（Core Ultra 5 125H 14C/18T） |
| RAM | 15.65 GiB（`env.memory.total_bytes=16799621120`）；启动时 `env.memory.free_bytes=527519744` |
| JDK | Oracle JDK 21.0.9；Surefire 测试 JVM `-Xmx384m` |
| Spring Boot | 4.1.2 |
| MySQL | `mysql:8.4`，实例 8.4.13；容器 **768 MiB / 2 vCPU**；`--innodb-buffer-pool-size=384M`（`@@GLOBAL.innodb_buffer_pool_size=402653184`）；`--skip-log-bin --innodb-flush-log-at-trx-commit=2 --innodb-log-buffer-size=64M --innodb-doublewrite=OFF --max-connections=100 --performance-schema=OFF`；REPEATABLE-READ；utf8mb4 / utf8mb4_0900_ai_ci；`max_allowed_packet=1048576`；`time_zone=SYSTEM` |
| Redis | `redis:8.4`，8.4.0；容器 **128 MiB / 0.5 vCPU** |
| Docker | Desktop 29.1.3；VM `NCPU=4 MemTotal=8329089024` |
| 前端 | Node 24.11.1、Playwright 1.58.1、Chromium 145.0.7632.6、Vite 8.3.6、Vue 3.5.45、element-plus 2.13.1、ol 10.11.0 |
| 服务端参数 | `vms.monitor.publish-interval-ms=2000`（默认，未覆盖）；WS 重鉴权 1000 ms（默认，未覆盖）；Hikari max=10 minIdle=10 |
| 网络 | simulator、浏览器与 server 均在本机；TCP/HTTP/WS 走 127.0.0.1 回环；底图 fixture 请求被 Playwright 中止，不参与延迟口径 |
| 时钟测量方法 | 同宿主共享操作系统时钟；每帧以 `offset = clientArrival − server_time` 校正，`latency = (render − offset) − payload.receivedAt`；服务端→浏览器单向网络与帧构建计入延迟，客户端→服务端单向折进 offset（保守估计）。`server_time`、`receivedAt`、`gpsTime` 均为带 +08:00 偏移的 OffsetDateTime |
| 并发现场 | 其他项目容器 `plp-dev-mysql-1948`、`pms-milvus-standalone`、`pms_redis`、`pms_mongo`、`pms-etcd`、`pms_minio` 与 ljf/pms dev server 在本轮期间运行；本 agent 未关闭、未重启、未清理这些资源，本机不是独占性能窗口 |

## 清理与边界

- `docker ps -a --filter name=testcontainers` 为空；本轮 `quizzical_ramanujan`（MySQL）、`funny_moore`（Redis）、`testcontainers-ryuk-4a14bb13…` 均已回收。
- 运行结束后无本 worktree 的 java/node/vite/ScenarioSimulator 残留进程；他人进程与容器未动。
- 本轮未新增或修改 migration（`git diff 3ed52f2..HEAD -- server/src/main/resources/db` 为空）；未改产品代码；未加测试后门。
- 默认 Playwright 清单仍为 `46 tests in 15 files`（`24-round1-playwright-list.log`）。

## 恢复条件与待办

再次尝试需同时满足：

1. 宿主可用内存达到门槛并**留出启动余量**：本轮 2.05 GB 的峰值在约 70 s 内跌至 0.33–0.45 GB，说明在当前的宿主基线下，单次 2.0 GB 读数不足以支撑 MySQL/Redis/Spring/Vite/Chromium/simulator 同时启动；需要用户释放内存或等待其他项目任务结束，使可用内存持续高于门槛。
2. 本机无其他项目 Maven/Testcontainers 并发；当前 `plp-dev-mysql-1948`、`pms_*` 容器与 ljf/pms dev server 由用户控制，本 agent 不关闭。
3. 恢复后按同一降配配置（或用户另行授权的配置）完成至少一轮 30 分钟测量；按 AC 还需重复测量，并重新记录环境、核对 Testcontainers/Ryuk 回收、Playwright 清单与 migration 零改动。
4. 若继续使用本降配，必须在证据中保持“降配数据不代表默认部署配置”的声明；不得把本轮或后续降配数字写入论文作为性能达标证据。

## 2026-11-24 默认口径尝试（round=2，中止于约 6 分 30 秒）

> **性质**：一次真实的默认口径启动尝试，被 harness 运行期内存守卫主动中止；**未完成 30 分钟稳态，不产生 p95、对账或缺失帧数据，不勾选任何 AC**。

### 口径与准备

- **默认口径**（经用户选择）：MySQL 容器 1536 MiB、`--innodb-buffer-pool-size=768M`、Redis 256 MiB、Surefire `-Xmx512m`、运行期主动中止线 **0.8 GB**。`PerfContainers.java` 与 harness 常量已从 2026-11-19 的降配值恢复为默认值，metrics 写入 `env.perf.resource_profile=default…`，不再使用 `env.perf.memory_downscale`。
- 用户授权释放的外部资源：停 `vms-desktop-local-*` 4 个容器、`pms_*` 5 个容器、关闭 Spotify、终止 sy_pms 的 node dev server。**结束后需恢复 `vms-desktop-local` 部署**。
- 构建：`mvnw.cmd -B -DskipTests package` BUILD SUCCESS，36.3 s（`evidence/24-default-package.log`）。
- 启动前 JDK 口径可用内存 4,570,370,048 B（4.57 GB），高于 2.0 GB 门槛。

### 时间线与内存

| 时间 | 事件 / 读数 |
|---|---|
| 15:32:29 | 首次 preflight：物理空闲仅 0.97 GB（清理后内存被重新占用），暂停并再次治理 |
| 15:35:21 | 外部采样器启动（60 s 一次） |
| 15:37:17 | 第一次启动命令因 PowerShell 拆分 `-Dsurefire.failIfNoSpecifiedTests=false` 未进入测试（Maven lifecycle phase 报错），无副作用 |
| 15:48:00 | 测试 JVM 启动；15:48:31 MySQL 就绪（1536 MiB / buffer pool 805,306,368 B）；15:48:45 Spring Boot 就绪 |
| 15:49:03 | 浏览器 WS 订阅建立；15:49:03.909 simulator steady 场景开始真实 TCP 负载 |
| 15:49:33 | 守卫 0.951 GB（低于 1.2 GB 警告线，高于 0.8 GB 中止线） |
| 15:50:33 / 15:51:33 / 15:52:33 | 0.961 / 1.061 / 1.060 GB |
| 15:53:33 / 15:54:33 | **1.418 / 1.938 GB**（回升，已高于警告线） |
| 15:55:03 | 用户在本机启动 Chrome（19 个进程，约 1.5–1.9 GB 常驻） |
| 15:55:33 | 守卫读到 **555,859,968 B（0.556 GB）< 800,000,000 B**，抛 `IllegalStateException` 主动中止本轮 |
| 15:55:38 | Maven BUILD FAILURE；harness `finally` 停止 browser/frontend/simulator，Ryuk 回收 MySQL/Redis |

外部采样（`evidence/logs/24-default-memory-watch.log`，物理空闲 GB）：15:48 1.50 → 15:49 0.84 → 15:50 0.88 → 15:51 0.95 → 15:52 0.93 → 15:53 1.27 → 15:54 1.81 → **15:55:31 0.53** → 15:56:32 1.15（中止后回升）。

### 部分数据（非验收）

| 项 | 实际 |
|---|---|
| 稳态时长 | 15:49:03.909 → 15:55:33.682，约 **389.8 s（6.5 分钟）**，占 30 分钟的 21.7% |
| send 行数 | **4,150**（POSITION 3,850 + REGISTER/AUTH/HEARTBEAT 各 100） |
| ack 行数 | **4,150**，全部 `ACK_SUCCESS`、`result=0` |
| `attempt` | 全部 1，位置重传 **0** |
| 理论点数 | 18,000（仅理论对照，实测仅为其中 21.4%） |
| summary TSV / frames.json | **未生成**（simulator 被 harness 停止，浏览器在写帧前结束） |
| 数据库对账 | **未执行**（未到达 `analyseDatabase`，容器已回收） |
| 两段延迟 | **未产生**，AC4 未判定 |

### 中止原因判定

- 本轮**不是产品瓶颈**：稳态期间 4,150 条位置/注册报文全部取得 `ACK_SUCCESS`，无重传、无失败 ACK；服务端 `Deadlock found` 0、`OutOfMemory` 0。
- 中止由**宿主可用内存不足**引起，且**最后一次跌落与用户启动 Chrome 的 30 秒窗口吻合**；此前两次采样已回升到 1.42/1.94 GB。
- 但 15:49–15:52 曾持续在 0.95–1.06 GB，**低于 1.2 GB 警告线**，说明默认口径在本机基线下余量仍然很薄；仅关闭 Chrome 不足以获得稳定余量，还需在启动前再多释放约 0.5–1 GB。

### 第二次尝试（16:13–16:15，中止于约 90 秒稳态）

启动前再释放 Chrome（18 进程）、Edge WebView（12）、Codex 与 30 个 MCP node 进程，JDK 口径回升到 4,611,174,400 B（4.61 GB）。16:11:39 外部采样 4.58 GB。

| 时间 | 读数 / 事件 |
|---|---|
| 16:12:39 | 外部采样 **3.03 GB**（Maven JVM、MySQL/Redis/Ryuk 容器启动中） |
| 16:13:28 | harness 记录 `env.memory.free_bytes=1,252,560,896`（**仅 1.25 GB**，已低于 1.2 GB 警告线） |
| 16:13:40 | 外部采样 **0.83 GB**（Spring Boot + Vite + Chromium + simulator 全部就绪） |
| 16:13:41.748 | simulator steady 场景开始真实 TCP 负载 |
| 16:14:11 | 守卫 0.842 GB，警告 |
| 16:15:11 | 守卫 **588,156,928 B（0.588 GB）< 0.8 GB**，主动中止 |
| 16:15:13 | Maven BUILD FAILURE，server 模块 2:41 min |

**部分数据（非验收）**：稳态 16:13:41.748 → 16:15:11.318，**约 90 秒**；send 1,148 行（POSITION 848 + REGISTER/AUTH/HEARTBEAT 各 100），ack 1,148 全部 `ACK_SUCCESS`，`attempt` 全部 1，重传 0；无 frames.json、无数据库对账、无两段延迟。

### 宿主容量结论

- 默认口径在全部就绪时共消耗 **约 3.75 GB**（4.58 → 0.83 GB），其中 MySQL 容器 1536 MiB 与 Docker VM 增长占主要部分。
- 本机总内存 15.65 GB，用户常驻应用（Spotify 1.07 GB、ChatGPT 1.47 GB、微信 1.42 GB、Edge WebView 0.45 GB、其他 Claude 会话约 2.07 GB）约占 6.5 GB，Windows 基线约 4 GB。
- 即使清空所有可关应用，预测可用内存在 5 GB 左右，扣除默认口径 3.75 GB 后余量不足 1.5 GB，低于 1.2 GB 警告线附近，**且 Spotify/ChatGPT 会自动重启，风险不可控**。
- 因此：**本机基线不支持默认口径的 30 分钟验收**；继续默认口径重试不具备可行性。

### 第三次尝试（2026-11-25 09:44–09:51，降配口径，中止于约 6.5 分钟）

经用户授权改用降配口径（MySQL 768 MiB / buffer pool 384M / Redis 128 MiB / 中止线 0.6 GB），启动前释放 Chrome、Spotify、微信、Edge WebView、MCP node 进程并停止 `pms_*`，JDK 口径 **3.90 GB**。

| 时间 | 读数 / 事件 |
|---|---|
| 09:43:36 | 外部采样 3.88 GB，构建成功（12.9 s） |
| 09:44:27 | harness 启动，`env.memory.free_bytes=3,901,345,792` |
| 09:44:33.739 | simulator steady 场景开始 |
| 09:45–09:46 | 3.68 / 3.67 GB（降配口径稳态，符合预期） |
| 09:46:57 | **ChatGPT 重启**（10 进程，约 1.3 GB） |
| 09:47:37 | 外部采样骤降至 **1.89 GB** |
| 09:50:52 | **Chrome 启动**（20 进程，约 1.9 GB） |
| 09:51:03.731 | 守卫读到 **547,082,240 B < 600,000,000 B**，中止 |
| 09:51:06 | Maven BUILD FAILURE，server 模块 7:03 min |

**部分数据（非验收）**：稳态 09:44:33.739 → 09:51:03.731 约 **390 秒**；send 4,152 行（POSITION 3,852 + REGISTER/AUTH/HEARTBEAT 各 100），ACK **4,152 全部 `ACK_SUCCESS`**，无重传。无 frames.json、无对账、无两段延迟。

**中止判定**：降配口径自身在 09:45–09:46 稳定于 3.67–3.68 GB，符合预期；随后用户应用（ChatGPT 09:46:57、Chrome 09:50:52）在本轮运行窗口内重新启动，占用约 3 GB，导致内存跌穿中止线。**这不是降配口径或产品的问题，而是宿主被并发用户应用挤占。**

### 第四次尝试（2026-11-25 10:27–11:06，降配口径，完整跑满 30 分钟；harness 断言误判）

清场后（Chrome/ChatGPT/Edge/微信/MCP node 全部终止、`pms_*` 停止），JDK 口径 5.0 GB 启动。运行 **32:59 min**，**30 分钟稳态完整完成，未被内存守卫中止**（全程可用内存 3.2–4.0 GB，最低 0.77 GB，未触 0.6 GB 线）。

**simulator 原始数据（完整）**

| 项 | 实际 |
|---|---|
| send 行数 | **18,300**（POSITION 18,000 + REGISTER/AUTH/HEARTBEAT 各 100） |
| ack 行数 | **18,300**，全部 `ACK_SUCCESS` |
| `attempt > 1`（重传） | **0** |
| 终端状态 | `OK` × 100，`summary_run_success=1` |
| 位置发送/成功 ACK | 18,000 / 18,000（与 100 × 180 理论值一致） |
| 浏览器 | `PERF_DONE frames=18000 sockets=1 closes=0 vehicleRows=100 pageErrors=0 consoleErrors=70`，exit code 0 |
| frames.json | 4.47 MB，18,000 帧全部有效（无 skip） |

**失败原因：harness 断言与 simulator 记录设计不一致**

`analyseSimulator` 断言 `connectControls == TERMINALS`（“每终端仅一次 CONNECT 控制行”），实际读到 0。查证：`ScenarioRunner.establish()` 只写 REGISTER/AUTH/HEARTBEAT 三类控制行，TCP 连接本身不写 CONNECT 行；只有 DISCONNECT/重连场景才写控制行。因此 STEADY 场景下该值**恒为 0**，原断言必然失败。

**修复**：改为断言 `connectControls == 0`（“稳态场景不得出现 DISCONNECT/CONNECT 控制行（无重连）”），并加注释说明判据。每终端接入一次仍由既有 `controlAttempts == 300` 断言覆盖。**不改产品代码、不改协议、不改 simulator 记录逻辑。**

**p95 预判（用该轮 18,000 帧按 harness 同一公式复算，非正式汇总）**

| 段 | 样本 | p50 | p90 | p95 | p99 | max |
|---|---|---|---|---|---|---|
| 接入段 | 550 | 1078 ms | 1771 ms | 1925 ms | 1942 ms | 1949 ms |
| 稳态 30 分钟 | 17,450 | 1143 ms | 1904 ms | **1934 ms** | 1953 ms | 2072 ms |

稳态 p95 = **1.934 s ≤ 3 s**。该轮因断言中断，未产出 harness 正式汇总、`track_point` 对账与两段延迟 metrics；正式证据以修复后的重跑为准。

**第 3 轮（同批启动）**：11:14 被 Claude Code 的后台内存压力回收器终止（当时 ChatGPT/微信重新启动占用约 2.4 GB），incomplete，作废。

### 第六次尝试（2026-11-25 11:48–12:21，降配口径，完整通过）

修复 `connectControls` 断言后清场（Chrome/ChatGPT/Edge/微信/Spotify 终止，Codex 按用户要求保留，`pms_*` 已停），JDK 口径 4.75 GB 启动，**BUILD SUCCESS，测试 1972 s（32.9 min），Failures 0 / Errors 0**。

#### 执行与资源

| 项 | 实际 |
|---|---|
| 命令 | `mvnw.cmd -B -pl server -am -Dtest=HundredTerminalPerfHarnessTest -Dsurefire.failIfNoSpecifiedTests=false -Dvms.perf=true -Dvms.perf.round=2 test` |
| run_id | `22-20261125-114905-465-seed20261124` |
| scenario_start | 2026-11-25T11:49:05.462509400 |
| 稳态窗口 | scenario_start + 60 s 起，止于 12:19 前后（30 分钟） |
| 运行期可用内存 | 稳定在 **3.66–3.72 GB**，最低未低于 2 GB，全程未触发 1.2 GB 警告 |
| simulator / browser 退出码 | 0 / 0 |

#### 发送与 ACK（simulator 原始数据）

| 项 | 实际 |
|---|---|
| send 行数 | **18,300**（POSITION 18,000 + REGISTER/AUTH/HEARTBEAT 各 100） |
| ack 行数 | **18,300**，`ACK_SUCCESS` 18,300，非成功 **0** |
| `attempt > 1` | **0**（无重传） |
| 位置发送 / 成功 ACK | 18,000 / 18,000 |
| 控制报文 | 300 发送 / 300 成功 ACK；`connect_controls = 0`（稳态无重连，符合设计） |
| 终端状态 | `OK` × 100，`summary_run_success = 1` |
| 理论对照 | 18,000 = 100 × 180，本轮**实测刚好等于理论**（无丢点） |

#### 数据库对账（真实 MySQL，非理论值）

| 查询 | 结果 |
|---|---|
| `SELECT COUNT(*) FROM track_point` | **18,000** |
| `SELECT COUNT(DISTINCT terminal_id, gps_time) FROM track_point` | **18,000** |
| `COUNT(*) − COUNT(DISTINCT …)` | **0**（无重复持久行） |
| `DISTINCT vehicle_id` / `DISTINCT terminal_id` | 100 / 100 |
| 每终端行数 | 100 台全部 **180** |
| `vehicle_last_position` 行数 | 100 |
| `outbox.status.DONE` | 100 |
| 异常行 | `alarm=0`、`telemetry_anomaly=0`、`track_retention_rejection=0`、`foreign_track_rows=0` |

**对账结论**：18,000 次发送 → 18,000 次 `ACK_SUCCESS` → 18,000 条唯一持久行，三者完全闭合。18,000 在此轮同时是实测值与理论值，不是外推。

#### 接收至浏览器应用更新延迟（AC4）

| 段 | 样本 | p50 | p90 | **p95** | p99 | max |
|---|---|---|---|---|---|---|
| 接入段（前 60 s） | 546 | 1133 ms | — | 1910 ms | — | 2029 ms |
| **稳态 30 分钟** | **17,454** | 1040 ms | 1747 ms | **1905 ms** | 1918 ms | 1937 ms |
| 全窗口 | 18,000 | 1113 ms | 1805 ms | 1905 ms | 1919 ms | 2029 ms |

- `ac4.p95_pass=true`，harness 断言 `steadyP95Ms ≤ 3000` 通过。
- 测量法：`latency = (render − offset) − payload.receivedAt`，`offset = clientArrival − server_time`；服务端→浏览器单向网络与帧构建计入延迟，客户端→服务端单向折进 offset，属保守估计。同宿主共享 OS 时钟，`offset` p50 = 11 ms、p95 = 27 ms、max = 91 ms，说明时钟校正稳定。
- 浏览器端：`sockets=1`、`closes=0`、`error_events=0`、`pageErrors=0`、`vehicleRows=100`、`visibility=visible`、`stream_status=●实时连接已建立`，18,000 帧全部含有效时间戳（`skipped=0`）。

#### 失败与重传

- 协议层：无失败、无拒绝、无超时、无重传（重传 0、非成功 ACK 0）。
- 浏览器端：无断连、无错误事件、无页面错误。
- `consoleErrors=70`：为前端控制台错误计数，未导致帧丢失（frames=18000 与实际位置点一致），需在后续轮次核查其内容；本轮未影响任何 AC 指标。
- 唯一曾出现的问题是 harness 自身的 `connectControls` 断言误判（已修复，见第四次尝试），与产品行为无关。

#### 可复现性补充验证（2026-11-25 12:27–12:40，10 分钟短跑）

在同一降配口径下追加一次 `-Dvms.perf.duration-ms=600000` 短跑（`vms.perf.round=repeat`），**BUILD SUCCESS，767.5 s**：

| 项 | 实际 |
|---|---|
| 位置发送 / 成功 ACK / 重传 | 6,000 / 6,000 / 0 |
| `track_point` COUNT(*) / DISTINCT | 6,000 / 6,000（闭合） |
| 终端 / 车辆覆盖 | 100 / 100 |
| 稳态 p95（5,458 样本） | **1886 ms**（p50 986、p90 1727、p99 1899） |
| 浏览器 | sockets=1、closes=0、pageErrors=0 |
| harness 标记 | `run.scale=smoke-non-acceptance`、`ac4.p95_pass=not-asserted-smoke` |

**定位**：该轮只用于验证断言修复后的流程可复现与降配口径稳定，**harness 自身标记其为非验收 smoke，不能替代 30 分钟的第二轮**。其 p95（1886 ms）与主轮（1905 ms）接近，可作为稳定性的旁证。

### 历史尝试汇总（均不构成验收证据）

| # | 日期/时间 | 口径 | 结果 | 中止原因 |
|---|---|---|---|---|
| 1 | 11-19 14:36 | 降配 | 90 s 中止 | harness 内存守卫（514 MB < 600 MB） |
| 2 | 11-24 14:36 | 默认 | 6.5 min 中止 | 用户启动 Chrome |
| 3 | 11-24 16:13 | 默认 | 90 s 中止 | 启动即 1.25 GB（默认口径需 3.75 GB） |
| 4 | 11-25 09:44 | 降配 | 6.5 min 中止 | ChatGPT 09:46:57 重启 + Chrome 09:50:52 |
| 5 | 11-25 10:27 | 降配 | **完整 30 min，断言误判** | `connectControls` 断言错误（已修复） |
| 6 | 11-25 11:29 | 降配 | 5 min 中止 | Chrome 31 进程占 3.62 GB |
| 7 | **11-25 11:48** | **降配** | **✅ 完整通过** | — |

### 本轮边界

- 未改产品代码、未加 migration、未加测试后门；仅把 `PerfContainers` 与 harness 常量恢复为默认值，并新增 `env.perf.resource_profile` 说明。
- Testcontainers 已回收（`docker ps -a --filter name=testcontainers` 为空），无本轮 java/node/vite 残留。
- **用户原有 `vms-desktop-local` 部署仍处于停止状态，待本轮全部验收结束后恢复。**

## 证据路径

| 证据 | 路径 |
|---|---|
| 本记录 | `.scratch/vehicle-monitoring/evidence/24-verification.md` |
| 2026-11-24 默认口径构建 | `evidence/24-default-package.log` |
| 2026-11-24 启动前快照 | `evidence/24-preflight-default.log` |
| 2026-11-24 外部内存曲线（60 s） | `evidence/logs/24-default-memory-watch.log` |
| 2026-11-24 第 1 次运行日志（含中止异常） | `evidence/24-round2-attempt1-aborted-run.log` |
| 2026-11-24 第 1 次 metrics | `evidence/logs/24-2-attempt1-aborted-metrics.log` |
| 2026-11-24 第 1 次部分 send/ack（非验收） | `evidence/logs/24-2-attempt1-aborted-simulator/22-20261124-154903-704-seed20261124-{send,ack}.tsv` |
| 2026-11-24 第 2 次运行日志（含中止异常） | `evidence/24-round2-attempt2-aborted-run.log` |
| 2026-11-24 第 2 次 metrics（启动即 1.25 GB） | `evidence/logs/24-2-attempt2-aborted-metrics.log` |
| 2026-11-24 第 2 次部分 send/ack（非验收） | `evidence/logs/24-2-attempt2-aborted-simulator/22-20261124-161341-577-seed20261124-{send,ack}.tsv` |
| 2026-11-25 降配构建 | `evidence/24-downscale-package.log` |
| 2026-11-25 外部内存曲线（60 s） | `evidence/logs/24-downscale-memory-watch.log` |
| 2026-11-25 第 3 次运行日志（含中止异常） | `evidence/24-round2-attempt3-aborted-run.log` |
| 2026-11-25 第 3 次 metrics（降配实际值） | `evidence/logs/24-2-attempt3-aborted-metrics.log` |
| 2026-11-25 第 3 次部分 send/ack（非验收） | `evidence/logs/24-2-attempt3-aborted-simulator/22-20261125-094433-641-seed20261124-{send,ack}.tsv` |
| 2026-11-25 第 4 次（完整 30 分钟、断言误判）运行日志 | `evidence/24-round2-assertfail-run.log` |
| 同上 metrics | `evidence/logs/24-2-assertfail-metrics.log` |
| 同上 18,300 send/ack 原始数据 | `evidence/logs/24-2-assertfail-simulator/22-20261125-103426-199-seed20261124-{send,ack}.tsv` |
| 同上浏览器原始帧（18,000 帧） | `evidence/logs/24-2-assertfail-frames.json` |
| 同上截图 | `evidence/logs/24-2-assertfail-screenshots/{ready,finished}.png` |
| 2026-11-25 第 3 轮（被回收器 kill）日志 | `evidence/24-round3-killedrun.log` |
| **2026-11-25 第 6 次（完整通过）运行日志** | **`evidence/24-downscale-round2-run.log`** |
| **同上 metrics（含 AC4 判定、对账、两段延迟）** | **`evidence/logs/24-2-final-metrics.log`** |
| **同上 18,300 send/ack 原始数据** | **`evidence/logs/24-2-final-simulator/22-20261125-114905-465-seed20261124-{send,ack}.tsv`** |
| **同上浏览器原始帧（18,000 帧）** | **`evidence/logs/24-2-final-frames.json`** |
| 同上子进程日志 | `evidence/logs/24-2-final-{browser,vite,simulator}.log` |
| 2026-11-25 第 5 次（完整但断言误判） | `evidence/logs/24-2-assertfail-*` |
| 2026-11-25 可复现性短跑日志 | `evidence/24-repeat-short-run.log` |
| 同上 metrics | `evidence/logs/24-repeat-metrics.log` |
| 2026-11-24 子进程日志 | `evidence/logs/24-2-attempt{1,2}-aborted-{browser,vite,simulator}.log` |
| 构建（两次） | `evidence/24-round1-package.log`、`evidence/24-round1-package-rerun.log` |
| Playwright 清单 | `evidence/24-round1-playwright-list.log` |
| 启动前环境与进程快照 | `evidence/24-round1-preflight-environment.log`、`evidence/logs/24-round1-preflight-snapshot-143156.log` |
| 门槛采样（15 s） | `evidence/24-round1-gate.log`、`evidence/logs/24-round1-gate.log` |
| 内存曲线（60 s） | `evidence/24-round1-memory-watch.log` |
| Maven/运行日志与异常 | `evidence/24-round1-run.log`、`evidence/24-round1-surefire.txt` |
| 本轮 metrics（含降配实际值与运行期内存） | `evidence/24-round1-metrics.log` |
| 部分原始 send/ack（非验收） | `evidence/logs/24-1-simulator/22-20261119-143712-205-seed20261124-{send,ack}.tsv` |
| 本轮 manifest | `evidence/24-round1-manifest.txt` |
| 子进程日志 | `evidence/24-round1-browser.log`、`evidence/24-round1-vite.log`、`evidence/24-round1-simulator.log` |
| 前序 09:55 中止轮（22 分钟旁证） | `evidence/logs/24-aborted-20261119-0955/24-1-simulator/22-20261119-095547-868-seed20261124-{send,ack}.tsv` |

## 逐条 AC（2026-11-25 单轮降配验收）

| AC | 要求 | 状态 | 依据 |
|---|---|---|---|
| 1 | 记录硬件、网络、版本、配置与时钟测量方法 | **✅ 满足** | metrics 的 `env.*`（OS/CPU/内存/JDK/Spring Boot/Docker/MySQL/Redis/前端包版本）、`env.network`、`env.clock.method`、`latency.offset.*`（p50 11 ms / p95 27 ms / max 91 ms） |
| 2 | 100 终端、10 s、30 min 完整运行并留原始数据 | **✅ 满足**（降配口径） | 18,300 send/18,300 ack 原始 TSV、18,000 帧 frames.json、32.9 min 运行日志；**降配口径，不代表默认配置** |
| 3 | 唯一持久行与发送/ACK 对账，18000 仅作理论对照 | **✅ 满足** | `track_point` COUNT(*)=18,000 = DISTINCT(terminal_id,gps_time)=18,000；与 18,000 成功 ACK 闭合，差集 0；每终端 180 行 × 100 |
| 4 | 接收至浏览器应用更新 p95 ≤ 3 s，测量可复现 | **✅ 满足**（单轮） | 稳态 p95 **1905 ms**（17,454 样本），`ac4.p95_pass=true`；短跑复测 1886 ms；测量公式与时钟校正已记录。**未完成 30 分钟第二轮** |
| 5 | 失败/重传逐条解释，不计入成功 | **✅ 满足** | 重传 0、非成功 ACK 0、协议失败 0；历史 7 次中止逐条记录原因，均未计入成功 |
| 6 | 瓶颈修复后重跑，或明确记录未达标 | **⚠️ 部分满足** | 修复 harness `connectControls` 断言误判后重跑并通过；但**默认口径在本机未达标**（需 3.75 GB，两次中止），已如实记录 |
| 7 | 不把本次结果外推为容量结论 | **✅ 满足** | 未作吞吐/容量外推；容量验收归 ticket 25；降配口径已标注不得写入论文 |
| 8 | 原始数据、汇总与证据路径留存 | **✅ 满足** | 见证据路径表，含 send/ack TSV、frames.json、metrics、运行日志 |

### 未完成与限制（不得略过）

1. **单轮**：ticket Validation 要求“测量至少重复一次”，本轮只完成 1 次 30 分钟验收；10 分钟短跑被 harness 自身标为 `smoke-non-acceptance`，不能替代。
2. **降配口径**：MySQL 768 MiB / buffer pool 384M / Redis 128 MiB / 中止线 0.6 GB。**数据不代表默认部署配置，不得写入论文作为性能达标证据。**
3. **默认口径不可行**：默认口径需约 3.75 GB，本机两次实测均被内存守卫中止。
4. **AC4 为单轮结论**：如需正式双轮证据，需在能提供 70 分钟稳定窗口的机器上重跑。
5. `consoleErrors=70` 未逐条核查，未影响帧完整性（18,000 帧全部有效）。

## 限制

- 本轮未完成验收：不对 p95、吞吐、容量或稳定性作任何结论；不把部分 send/ack 或前序 smoke/22 分钟中止轮的数字当作 AC 结果。
- 降配配置下的环境与数据均不代表默认部署配置，不得写入论文作为性能达标证据。
- 仅发起单轮且该轮中止，未满足 AC 的重复测量要求。
