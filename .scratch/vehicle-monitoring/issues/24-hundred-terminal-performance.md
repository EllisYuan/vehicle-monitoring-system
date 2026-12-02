# 24: 100 终端性能验收

Status: resolved
Labels: ready-for-agent
Type: task
Blocked by: 22

## What to build

在专用环境运行 100 台模拟终端，10 秒间隔，持续 30 分钟，记录服务器硬件、网络、版本（JDK、Spring Boot、MySQL、Redis、前端 build）、JVM 与数据库配置以及时钟测量方法。按实际发送数与成功 ACK 数对账唯一持久行；理论约 18000 点只作对照，不作为实测数。测量接收至浏览器应用更新延迟，取 p95 ≤3 秒，并说明端到端测量法（报文接收时间戳与浏览器渲染时间戳的同源或校正关系）。失败、丢包、重传逐条解释，不混入成功统计。发现瓶颈时修复后重跑，无法修复则明确记录未达标。不等待 23 完成，不以本次结果外推容量上限。负载由 22 的综合场景驱动，车辆与终端一一绑定，数据经真实 TCP 与鉴权流程进入；浏览器使用实际页面而非接口轮询，数据库为真实 MySQL。输出原始数据与汇总，测量至少重复一次，若不达 p95 目标则分析接收、事务、推送与渲染各段并修复后重跑，修复与重跑均留记录。

## Spec coverage

主：US89、AC32。次（复验）：US90 目标、实测、失败分别记录。详见 [spec](../spec.md)。

## Acceptance criteria

- [x] 记录硬件、网络、版本、配置与时钟测量方法
- [x] 100 终端、10s、30min 完整运行并留原始数据（降配口径）
- [x] 唯一持久行与发送/ACK 对账，18000 仅作理论对照
- [x] 接收至浏览器应用更新 p95 ≤3 秒，测量可复现（单轮，p95=1905 ms）
- [x] 失败/重传逐条解释，不计入成功
- [ ] 瓶颈修复后重跑，或明确记录未达标
- [x] 不把本次结果外推为容量结论
- [x] 原始数据、汇总与证据路径留存

> 2026-11-25：降配口径单轮完整通过（30 分钟、18,000 点、p95 1905 ms）。AC6 保持未勾：harness 断言误判已修复并重跑通过，但默认口径在本机两次中止，未达“修复后默认口径重跑”。**仅 1 轮**，未满足 Validation 的重复测量要求；降配数据不代表默认部署配置，不得写入论文。

## Scope boundaries

不替代 25 号 30 天容量验收；不优化到生产级高可用；不改业务规则与协议；不引入压测专用业务接口或测试后门；不把理论 18000 写成实测；不声称满足全部运营容量。

## Validation

以专用环境实际 TCP 负载、浏览器端测量与真实 MySQL 结果核对；延迟以浏览器实际渲染更新为准，不以服务端发送时间代替；保存原始发送、ACK、持久行与延迟数据；记录环境与命令。未执行项不得勾选。

## Comments

依赖 22 的可重复多车场景作为负载来源；与 25 号容量验收分开执行，结论不互相外推。

## Answer

**2026-11-25：降配口径单轮完整通过，AC1/2/3/4/5/7/8 满足，AC6 部分满足。**

### 最终验收结果（run_id `22-20261125-114905-465-seed20261124`）

- **运行**：100 终端 × 10 s × 30 min，32.9 min，`BUILD SUCCESS`，Failures 0 / Errors 0。
- **发送/ACK**：send 18,300（POSITION 18,000 + REGISTER/AUTH/HEARTBEAT 各 100），`ACK_SUCCESS` **18,300**，非成功 0，重传 **0**。
- **数据库对账**：`track_point` `COUNT(*)=18,000`，`COUNT(DISTINCT terminal_id,gps_time)=18,000`，差集 0；`DISTINCT vehicle_id=100`、`DISTINCT terminal_id=100`；每终端 180 行；`vehicle_last_position=100`、`outbox DONE=100`；`foreign_track_rows=0`。发送 = 成功 ACK = 唯一持久行，三者闭合。
- **延迟（AC4）**：稳态 17,454 样本，p50 1040 / p90 1747 / **p95 1905** / p99 1918 / max 1937 ms；接入段 546 样本 p95 1910 ms；`ac4.p95_pass=true`（阈值 3000 ms）。浏览器 `sockets=1`、`closes=0`、`pageErrors=0`、`vehicleRows=100`，18,000 帧全部有效。
- **可复现性旁证**：10 分钟短跑 6,000/6,000 对账闭合、稳态 p95 1886 ms，但 harness 标记 `smoke-non-acceptance`，不能替代第二轮。

### 口径与代码改动

- **降配口径**（经用户授权）：MySQL 768 MiB、`--innodb-buffer-pool-size=384M`、Redis 128 MiB、运行期中止线 0.6 GB、Surefire `-Xmx512m`（未改）。metrics 写入 `env.perf.resource_profile=downscale…` 并声明不得写入论文。
- **修复一处 harness 断言误判**：`analyseSimulator` 原断言 `connectControls == 100`，但 `ScenarioRunner.establish()` 只为 REGISTER/AUTH/HEARTBEAT 写控制行、TCP 连接不写 CONNECT 行，STEADY 场景下该值恒为 0。改为 `connectControls == 0`（“稳态不得出现 DISCONNECT/CONNECT 控制行”），每终端接入一次仍由 `controlAttempts == 300` 覆盖。**未改产品代码、未改协议、未改 simulator 记录逻辑、未加测试后门。**

### 未完成项

1. **仅 1 轮 30 分钟验收**，未满足 ticket Validation 的“测量至少重复一次”。
2. **默认口径在本机不可行**：实测需约 3.75 GB，两次尝试均被内存守卫中止（11-24 两次记录在案）。
3. **AC6 未勾**：断言修复后已重跑通过，但默认口径“修复后重跑”未达成，明确记录为未达标。
4. 降配数据**不代表默认部署配置，不得写入论文**。

### 历史（保留）

2026-11-19 降配单轮曾于 14:38:42 被内存守卫中止（514,621,440 B < 600,000,000 B），未产生 30 分钟数据。2026-11-24 默认口径两次尝试分别中止于 6.5 分钟与 90 秒。2026-11-25 共 7 次尝试，前 6 次因外部应用占用内存或断言误判失败，第 7 次通过。全部原因逐条记录于 `evidence/24-verification.md`。


### 证据路径

- `.scratch/vehicle-monitoring/evidence/24-verification.md`（完整记录，含 7 次尝试逐条原因）
- 最终轮运行日志：`evidence/24-downscale-round2-run.log`
- 最终轮 metrics（AC4 判定、对账、两段延迟）：`evidence/logs/24-2-final-metrics.log`
- 最终轮 18,300 send/ack：`evidence/logs/24-2-final-simulator/22-20261125-114905-465-seed20261124-{send,ack}.tsv`
- 最终轮浏览器原始帧（18,000 帧）：`evidence/logs/24-2-final-frames.json`
- 最终轮子进程日志：`evidence/logs/24-2-final-{browser,vite,simulator}.log`
- 可复现性短跑：`evidence/24-repeat-short-run.log`、`evidence/logs/24-repeat-metrics.log`
- 历史尝试：`evidence/24-round2-{attempt1-aborted,attempt2-aborted,attempt3-aborted,assertfail}-run.log`、`evidence/24-round2-attempt5-aborted-run.log`、`evidence/24-round3-killedrun.log`、`evidence/24-round1-*`

### 环境恢复

- 本轮经用户授权停止 `vms-desktop-local` 与 `pms_*` 容器、终止 Chrome/ChatGPT/Edge/微信/Spotify 与 MCP node 进程；**结束后已重新启动 `vms-desktop-local` 四个容器（healthy）**。
- Testcontainers（MySQL/Redis/Ryuk）已由 Ryuk 回收，`docker ps -a --filter name=testcontainers` 为空；无本轮 java/node/vite 残留。
