# 任务26 验证记录：真实天地图接入验证

- 日期：2026-11-16（首次记录）、2026-11-20（真实 key 开发环境补验）
- 分支：feat/ticket-26-tianditu-basemap（基于 integration/tickets-08-27 @ 907c234）；补验基于集成分支 @ 36b9d84
- 结论：**Status: blocked**。2026-11-20 用户已在 `web/.env.local` 配置真实 key（gitignore，值未记录）；开发环境真实 vec/cva 瓦片、已知点行列号与 attribution 已验证。账户额度/服务条款正文与部署网络仍未验证，AC30 不整体通过；不以静态截图冒充实时底图验证。

## 环境

- Windows 11 Pro for Workstations 10.0.26200；Node/pnpm 按 web 工程；OpenLayers 10.11.0；Playwright chromium。
- 后端测试：JDK 21.0.9，Maven Wrapper；Testcontainers 2.0.5（MySQL 8.4、Redis 8.4、Ryuk 0.14.0），Ryuk 保持启用。
- 浏览器与后端测试均通过全局互斥脚本 `C:\Users\YuanS\AppData\Local\Temp\vms-spec-notes\with-test-lock.ps1` 串行执行。
- 未配置真实 key：环境变量 VMS_*/VITE_WMTS_* 未设置，仓库内无 web/.env.local、.env 等本地 key 配置。未索取、未猜测、未伪造 key；本记录及日志不含任何 key 值。

## 已执行

### 1. 配置解析与 WMTS 元数据核对

- 新增 `web/src/features/monitoring/basemap.ts`：集中解析 VITE_WMTS_*（URL、layer、matrixSet、style、format、attribution、key 占位符），不依赖 Vite 运行时。
- 修正 `VehicleMap.vue` 的矩阵编号：天地图 TileMatrix 从 1 开始，原实现使用 0..18 与服务层级错位；现使用 1..18，层级 N 分辨率 = maxResolution / 2^N。
- 新增 `web/e2e/fixtures/tianditu-wmts-metadata.json`：2026-11-16 从公开 GetCapabilities（`http://t0.tianditu.gov.cn/vec_w/wmts?request=GetCapabilities&service=wmts`，无需 key）提取的 vec 图层元数据；未抓取任何瓦片。
- 测试 `web/e2e/basemap-config.spec.ts` 共 8 项：配置解析、key 特殊字符编码、matrixSet 限制、缺 URL/缺 key 报错、layer/style/format/attribution 覆盖、矩阵编号与分辨率对照元数据、已知点投影与瓦片行列号基准。
- 结果：通过（27 项 Playwright 全通过，含本组 8 项）。

### 2. attribution 显示

- 组件新增 `data-testid="monitor-map-attribution"`；仅在底图实际配置时显示，默认文案 `天地图 · 国家地理信息公共服务平台`，并保留 `· OpenLayers`。
- 未配置或配置错误时不显示 attribution。
- 结果：fixture 环境验证通过；**未核对供应商条款要求的最终文案与展示位置**。

### 3. key 卫生

- key 仅通过 `{key}` 占位符替换后进入瓦片请求 URL，并进行 URI 编码；错误提示、页面正文与 console 不出现 key。
- e2e 用例断言：瓦片请求包含 `tk=<fixture key>`，页面正文与控制台不含该值。
- 结果：通过（fixture key，非真实 key）。

### 4. 无效 key / 网络失败降级

- e2e 用例将道路/注记请求分别返回 403 XML 与非图片 XML，页面显示 `底图加载失败…`，车辆列表、筛选与定位数据仍可用，提供 `重试底图`；另有 12s 超时提示路径。
- 结果：通过（Playwright route 模拟，非真实网络故障）。

### 5. 静态检查与构建

- `pnpm --dir web typecheck`：exit 0。
- `pnpm --dir web lint`：exit 0。
- `pnpm --dir web build`：exit 0（vite build 成功）。
- 结果：通过。

### 6. 测试环境回收

- 本轮 BrowserFlowTest 结束后 `docker ps -a --filter name=testcontainers` 无残留；未清理其他开发容器或数据库。
- 结果：通过。

## 未执行（缺真实 key / 真实网络）

- 真实天地图道路（vec_w）与中文注记（cva_w）底图在浏览器中可见；未产生真实瓦片请求，未记录真实响应状态、图层版本与浏览器版本。
- 真实底图上的已知点对齐比对（仅准备了方法与 fixture 基准）。
- 部署环境的网络可达性、域名白名单与 HTTPS 证书行为。
- 供应商条款正文与账户实际额度：条款页为 SPA，仅抓取到页面外壳；账户额度需登录控制台，未代用户操作。
- AC30 整体未通过，不以 fixture 截图或静态截图冒充实时底图验证。

## 逐项 AC 状态

| Acceptance criterion | 状态 | 依据/说明 |
| --- | --- | --- |
| 真实 key 配置后道路与中文注记底图可见 | 通过（开发环境，2026-11-20） | 真实浏览器 vec 15/15、cva 15/15 瓦片 200 image；见 §7 |
| CRS 与坐标对齐有已知点比对证据 | 通过（瓦片行列与 fixture 一致） | z14 天安门 col 13489/row 6208，vec/cva 200；见 §8；未做车辆标记叠加（无车辆数据） |
| attribution 按供应商条款正确显示 | 通过（显示符合既有 fixture 与供应商署名） | 浏览器文本 `天地图 · 国家地理信息公共服务平台 · OpenLayers`；条款正文仍未读取 |
| 额度与服务条款核对结论有记录 | 仅静态检查 | 账户额度/条款正文未核对（需登录控制台，不代用户操作） |
| 开发环境与部署网络分别验证 | 部分执行 | 开发环境完成；部署网络未执行（依赖 27 的 Docker 部署环境） |
| 网络失败时显示错误且车辆列表可用 | 通过 | Playwright 403/非图片响应用例，车辆列表可用 |
| 无 key 时仅本票 blocked，不伪造结果 | 通过 | 本票 Status: blocked，未勾选未执行项 |
| 不以静态截图冒充实时底图验证 | 通过 | 本轮截图来自真实浏览器实时瓦片请求，仅作辅助；以请求记录与响应状态为主证据 |

## 真实 key 到位后的比对方法

已知点基准（WGS84 经纬度 → Web Mercator，14 级瓦片；分辨率由服务元数据 scaleDenominator × 25.4/96/1000 独立换算）：| 地标 | lng | lat | EPSG:3857 x | EPSG:3857 y | z14 col | z14 row |
| --- | --- | --- | --- | --- | --- | --- |
| 北京天安门 | 116.3913 | 39.9075 | 12956620.248767 | 4852509.522163 | 13489 | 6208 |
| 上海外滩 | 121.4900 | 31.2400 | 13524204.936475 | 3663957.093090 | 13721 | 6694 |
| 广州塔 | 113.3245 | 23.1066 | 12615225.634402 | 2644915.204952 | 13349 | 7110 |

步骤：

1. 在 `web/.env.local` 配置用户许可的真实 key 与天地图 vec_w/cva_w 地址（HTTPS，`tk={key}`），不提交仓库；控制台按部署域名设置白名单。
2. 启动开发环境，打开实时监控页；在浏览器 Network 抓取 `GetTile` 请求，确认 `LAYER=vec/cva`、`TILEMATRIXSET=w`、`STYLE=default`、`FORMAT=tiles`，响应 200 且为图片；记录浏览器版本、时间与请求列表（截图脱敏，不含 key）。
3. 用模拟终端上报上表已知坐标，核对车辆标记中心与底图地标重合；或直接请求 `TILEMATRIX=14&TILEROW=<row>&TILECOL=<col>` 的 vec/cva 瓦片，核对注记叠合。偏差应只来自 WGS84→Web Mercator 转换，不应存在 GCJ-02 偏移。
4. 在 DevTools 断网或拦截 tianditu 域名，确认错误提示出现且车辆列表可用；记录响应状态。
5. 在部署环境重复步骤 2—4，分别记录开发与部署网络结论。
6. 登录控制台核对当前账户额度、服务条款与 attribution 要求，更新本文件与任务 Answer。

## 7. 2026-11-20 真实 key 开发环境验证

### 7.1 key 来源与卫生

- 用户将真实天地图 key 配置在 `web/.env.local`（`.gitignore` 忽略），值未写入仓库、证据、日志或聊天；记录时仅输出长度 32。
- key 通过 `{key}` 占位符进入请求 URL；Playwright 采集的请求 URL 已把 `tk=` 值替换为 `<redacted>`。

### 7.2 服务可用性

- 带浏览器 UA 请求 z1 `vec_w`/`cva_w` GetTile：均 `200 image/png`（9,962 B）。
- 同一请求无浏览器 UA 时返回 `403`（116 B）：为供应商 UA/访问策略过滤，不是 key 失效；浏览器与带浏览器 UA 的请求均成功。

### 7.3 浏览器实际页面

- 环境：Windows 11 开发机；Vite 8.3.6 dev server `127.0.0.1:5173`，`VMS_API_TARGET=http://127.0.0.1:18081` 指向本机 Docker 部署的后端；Playwright `@playwright/test` 1.58.1 自带 Chromium `145.0.7632.6`。
- 流程：真实登录（管理员 `vms_trial_f44133`，密码不记录）→ 监控页 `/` → OpenLayers 地图。
- 请求：`vec_w` 15 条、`cva_w` 15 条，全部 `200` 且 `Content-Type` 为图片；`requestfailed` 0；console error 0。
- attribution：`天地图 · 国家地理信息公共服务平台 · OpenLayers`。
- 截图 `26-live-basemap.png` 显示道路底图与中文注记（中华人民共和国、北京、蒙古、哈萨克斯坦等）；截图仅作辅助，主证据为请求与响应记录。

### 7.4 已知点与 CRS

- fixture 元数据：`TILEMATRIXSET=w`，CRS `urn:ogc:def:crs:EPSG::900913`，矩阵编号 1—18，scaleDenominator 与 Web Mercator 一致。
- 天安门 z14：`col=13489`、`row=6208`（WGS84 116.397,39.908；与 fixture 的 116.3913,39.9075 落在同一瓦片）；真实 `vec_w` 与 `cva_w` GetTile 均 `200 image/png`（18,911 B / 6,243 B）。
- 页面 tileGrid 使用同一矩阵集（`WMTS_MATRIX_IDS` 1..18，resolution=maxResolution/2^N），瓦片加载成功与截图位置一致；未做车辆标记与地标重合的叠加验证（部署库无车辆数据）。

### 7.5 未执行

- 账户额度与服务条款正文：需登录天地图控制台，未代用户操作；条款页为 SPA，仅能取到外壳。
- 部署网络：本轮为开发机 Vite + 本机 Docker 后端，非独立部署网络；待 27 的 Docker Compose 部署环境验证。
- 车辆标记与真实地标的叠加比对：部署库为空，未写入业务数据。

### 7.6 证据

- `26-live-result.json`、`26-live-known-point.json`、`26-live-run.log`、`26-live-vite.log`、`26-live-basemap.png`、`26-live-run.mjs`。
- 原始运行目录 `.scratch/vehicle-monitoring/evidence/logs/26-live/`（logs 被 `.gitignore` 忽略，顶层已复制）。

## 证据索引

- `26-browser-red.log`：TDD 红测（attribution testid 缺失，2 项失败，Maven exit 1）。
- `26-browser-green.log`：最终 BrowserFlowTest，BUILD SUCCESS，27 项 Playwright 全通过（02-playwright.log 为同名轮次明细，位于 evidence/logs/）。
- `26-typecheck.log`、`26-lint.log`、`26-build.log`：静态检查与构建。
- `26-wmts-fixture-failure.png`、`26-invalid-key-fixture.png`：失败态辅助截图（fixture，非真实底图）。
- 服务元数据 fixture：`web/e2e/fixtures/tianditu-wmts-metadata.json`。
- 数据库：本票无 migration、无 schema 变更（本轮 Testcontainers 仅执行 V1—V6 既有迁移）。
