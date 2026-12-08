# FlowBoard 分阶段实施计划（Implementation Plan）

- **状态**：Completed（Phase 0–7 全部验收通过）
- **日期**：2026-12-08
- **实施原则**：遵循 [`docs/sdd.md`](./sdd.md) 的五步交付节奏，**垂直切片、尽早打通 Native + SQLite 与 Cloudflare + D1 双端 SSR 骨架**，再逐层叠加领域能力与桌面级交互，严禁等到后期才适配 D1 或 SSR。

---

## 里程碑总览

| 阶段 | 目标与主题 | 覆盖 `REQ-FB-*` | 核心产出 |
| :--- | :--- | :--- | :--- |
| **Phase 0** | 工程骨架、双端 SSR + 双库 Hello World 贯通 | `INFRA-01 ~ 07` | `moon.work` 联调、`migrations/0001~0003`、D1 守卫代理、Native 单二进制与 `wrangler dev` 均跑通 React 19 SSR + `/api/v1/health` |
| **Phase 1** | 账号认证、Session/CSRF、个人空间与冷启动 | `AUTH-01 ~ 03`, `FOCUS-01 ~ 04` | 注册/登录/登出、4 条冷启动引导卡片、收集箱/今日聚焦/即将到来/我创建的/私人清单全栈闭环 |
| **Phase 2** | 共享项目、自定义分栏、模板库与双视图工作台 | `PROJ-01 ~ 04`, `UI-01 ~ 02` | 三栏一屏工作台、清单↔看板切换、多维过滤、列 WIP 提醒、4 套模板、视觉降噪缩略卡片 |
| **Phase 3** | 任务全生命周期、拖拽流转、5 秒撤销与 7 天折叠 | `TASK-01, 03, 04, 06`, `FLOW-01 ~ 03, 06 ~ 07` | 连续回车快创、LexoRank 拖拽、完成框↔已完成列双向联动、跨空间隐私确认、右侧抽屉、子任务、评论动态、撤销与折叠 |
| **Phase 4** | 4 级 RBAC、邀请审批、防呆保护、回收站与通知 | `COLLAB-01 ~ 03, 06 ~ 08` | 权限矩阵强校验、邮箱/链接邀请与审批、非空列迁移、成员离场交接、30 天回收站 + 定时清理、低噪音通知 |
| **Phase 5** | 在场绿环、描述编辑锁、FTS5 搜索与附件上传 | `TASK-05`, `COLLAB-04 ~ 05` | `presence_leases`/`edit_locks` + 合并轮询 `/sync`、FTS5 瞬时搜索、本地 FS / CF R2 附件上传下载 |
| **Phase 6** | 进阶效率交互（行内语法、悬停单键、批量悬浮条） | `TASK-02`, `FLOW-04 ~ 05`, `UI-03` | 自然语言日期/`@`/`#`/`!1-4` 实时解析与退格还原、`Space`/`M`/`D`/`P`/`E` 悬停快捷键、Shift 多选批量操作条、平板/移动自适应 |
| **Phase 7** | 双端全量验收、性能与发布硬化 | 全量 `REQ-FB-*` | Native 单二进制压测与优雅停机验证、Cloudflare 生产部署验收、OpenAPI/Eden 漂移检查与文档回写 |

---

## 详细阶段计划与验收门禁

### Phase 0：双端底座与 Track B SSR 最小垂直切片

**核心交付物**：
1. 根配置：`.gitattributes`（LF）、`moon.work`（挂载 `../ciallo/packages/*`）、`moon.mod`、`wrangler.toml`。
2. 迁移脚本：`migrations/0001_init_core.sql`、`0002_init_collab_and_fts.sql`、`0003_init_leases.sql`。
3. 最小跨目标包骨架：`packages/{domain,contract,ports,repo,service,app}`（零 `#cfg`，`-all+native+js`）。
4. **D1 约束守卫测试代理**（`packages/repo/d1_guard_test.mbt`）：包装内存 `SqliteDriver`，在测试期强制模拟 `D1Tx` 行为（事务内 `RETURNING` 报错、写后读报错、单句 >100 绑定参数报错、`execute` 返 `0L`）。
5. 前端工程 `frontend/`：React 19 + Vinext + `vite.config.ts` WinterTC Shim + `scripts/gen-contracts.mjs`（生成 `api.client.ts`）。
6. 双运行时壳：
   - `cmd/server-native`：支持 `DEV_PROXY_URL`（开发态 `DevProxyEngine`）与生产态 `QjsSsrEngine::from_embedded` + SQLite WAL 自动迁移；
   - `cmd/worker-cf`：`worker.mbt` + `worker.mjs`（`JsNativeModuleEngine` + `env_mapper` 每请求绑定 D1/R2）。

**验收门禁**：
* `moon fmt --check`
* `moon check --target native --deny-warn` & `moon check --target js --deny-warn`
* `moon test --target native`（验证 `migrations/0001~0003` 在 SQLite 内存库幂等执行）
* Native 单二进制启动访问 `/` 与 `/api/v1/healthz` 返回 `200`
* `wrangler dev`（本地 Miniflare D1）执行迁移后访问同路由返回 `200`

---

### Phase 1：认证安全、个人效能中心与冷启动

**核心交付物**：
1. `packages/service/auth_service.mbt`：注册、登录（`Pbkdf2Hasher`）、Session 轮换、登出、个人资料更新；注册时单事务原子创建 `Inbox` + 示例共享项目（含 4 条 PRD 引导卡片）。
2. `packages/service/focus_service.mbt`：`bootstrap`、`inbox`、`today`（逾期 + 今日截止 + `planned_today_date` 不改原截止日）、`upcoming`、`created-by-me`、私人清单 CRUD（严格防越权）。
3. 前端 `/login`、`/register`、`/app/today`、`/app/inbox`、`/app/upcoming`、`/app/lists/:id` SSR 首屏内调 + 左侧三段式导航框架。

**必测用例**：
* 密码错误 `401`、重复邮箱 `409`、未登录访问 `/api/v1/bootstrap` 返 `401`、未登录 SSR `/app/today` 重定向 `/login`；
* 跨用户访问他人私人清单返回 `403`/`404`；
* 加入今日计划后验证 `due_at` 保持不变；
* 全量测试通过 D1 守卫代理。

---

### Phase 2：共享项目、自定义分栏、模板库与双视图工作台

**核心交付物**：
1. `packages/domain/lexorank.mbt`：纯同步 Fractional Index 排序算法与边界重平衡单测。
2. `packages/service/project_service.mbt`：共享项目 CRUD、4 套内置模板（敏捷/市场/内容/空白）单事务初始化、自定义分栏（增改色/WIP 上限/横向调序）、公共标签库、用户侧边栏星标/置顶/拖拽排序。
3. 前端三栏弹性工作台（左侧可折叠为图标栏 + 中央清单/看板胶囊切换 + 过滤工具条 + WIP 列头预警 + 严格空值隐藏最多四要素的缩略卡片）。

**必测用例**：
* 4 套模板在 D1 守卫代理下均无 >100 参数异常；
* 清单与看板共享同一查询条件（`only_mine`/`only_overdue`/`hide_completed`/多维筛选/排序）；
* 超出 `wip_limit` 返回明确计数供前端高亮预警。

---

### Phase 3：任务完整体系、拖拽流转、右侧抽屉与完成消噪

**核心交付物**：
1. 任务极速创建（仅标题即可）、完整详情 API（含子任务、评论、不可篡改 `activity_logs`）、乐观锁更新（`version`）。
2. 拖拽流转 API（同列/跨列/跨空间移动），前端拖拽联动与「私人/收集箱 → 共享项目」隐私确认弹窗。
3. 完成框 ↔ `已完成` 列双向联动（记录/退回 `prev_column_id`，前端 0.8s 动效后入列）。
4. 5 秒后悔药撤销条（勾选完成/归档/删除均可秒级撤销恢复）＋ `已完成` 列 7 天自动折叠与「查看更早已完成」分页展开。
5. 右侧非阻塞详情抽屉（占宽 ~35%，点击左侧其他卡片平滑切换上下文）。

**必测用例**：
* 勾选完成 → 退回原列 → 原列已删时回退首个非完成列；
* 跨空间拖拽校验目标项目写权限并写审计日志；
* 乐观锁版本冲突返回 `409 OPTIMISTIC_LOCK_CONFLICT`；
* 完成超 7 天卡片默认不出现在主看板 `已完成` 列，但出现在 `/archived-done` 与搜索中。

---

### Phase 4：四级 RBAC、邀请审批、防呆保护、回收站与低噪音通知

**核心交付物**：
1. `packages/domain/rbac.mbt`：纯函数穷举实现 PRD 第五章 4×7 权限矩阵（`Owner`/`Admin`/`Member`/`Viewer`），100% 单元测试覆盖每个单元格。
2. 邮箱邀请 + 分享链接（有效期/预设角色/需管理员审批开关/一键重置）与审批入组闭环。
3. 两大硬防呆保护：
   - 非空列删除拦截（`409 COLUMN_NOT_EMPTY`）＋ 单事务迁移卡片后删列；
   - 成员移出/退出拦截（`409 MEMBER_HAS_ACTIVE_TASKS`）＋ 单事务批量交接（转交指定人 / 退回未指派池）。
4. 项目级 30 天回收站（按删除人/时间检索 + 原位恢复）与后台清理服务（Native `Lifecycle` + CF `to_scheduled_handler` Cron）。
5. 低噪音通知收件箱（仅指派/`@提及`/即将逾期/被他人退回 4 类触发）＋ 导航栏未读红点。

**必测用例**：
* RBAC 4 角色 × 全部敏感接口权限边界矩阵测试；
* 非空列删除不传目标列必返 `409`，传目标列后卡片总数守恒；
* 成员离场未传交接模式必返 `409`，两种交接模式在 D1 守卫代理下原子完成（含 >100 条任务分片交接场景）。

---

### Phase 5：在场感知、描述编辑锁、FTS5 全局搜索与附件存储

**核心交付物**：
1. `SqlLeaseRealtimeHub`：实现 `presence_leases`（TTL 30s）与 `edit_locks`（TTL 45s，原子 `UPSERT` 抢锁）及合并轮询接口 `POST /api/v1/projects/:id/sync`。
2. 前端集成：项目头部在线成员绿环、详情抽屉描述框聚焦抢锁/15s 续租/失焦释放、他人占用时只读提示「XXX 正在编辑此描述…」并在解锁后自动刷新正文。
3. `task_search_fts` FTS5 索引同步写入与 `/api/v1/search`（跨有权项目检索标题/正文/子任务/评论，带项目与负责人过滤）。
4. `BlobStore` 双实现：`FsBlobStore`（Native 本地目录）与 `R2BlobStore`（CF R2 FFI）＋ 富文本粘贴/拖拽附图与鉴权下载。

**必测用例**：
* 并发抢锁：A 持锁期内 B 抢锁返回 `423 EDIT_LOCK_HELD`，A 强行携带过期/错误 token 更新描述被拒，锁过期或 A 释放后 B 可成功接管；
* FTS5 搜索严格过滤无权访问的私人清单与其他共享项目；
* 附件超限（>10MB）与非法 MIME 被拒、非项目成员下载附件返回 `403`。

---

### Phase 6：进阶效率交互与响应式打磨

**核心交付物**：
1. 行内自然语言与快捷令牌解析器（`frontend/lib/quick-parse.ts` + 后端兜底校验）：日期词（`明天下午4点`/`周五`/`12月25日`）、`@成员`、`#标签`、`!1~4` 实时高亮、自动剥离与单次退格还原纯文本。
2. 全局极速新建浮层（快捷键呼出，一句话+选项目回车投递）。
3. 鼠标悬停单键快捷键（`Space`/`M`/`D`/`P`/`E`，自动屏蔽输入框聚焦状态）。
4. `Shift` 连选与多选批量操作悬浮条（批量指派、顺延截止日、移列、贴标、归档，后端严格 80 参数分片）。
5. 平板/移动端自适应布局收尾。

---

### Phase 7：双端全量验收与发布硬化

**核心交付物**：
1. 同套 Playwright / HTTP E2E 套件分别对 **Native 单二进制 + SQLite** 与 **`wrangler dev` + Miniflare D1/R2** 跑通全流程。
2. Native 生产单二进制冷启动、`SIGTERM` 优雅排空、`ciallo-qjs-pack --check` 幂等校验。
3. Cloudflare 生产部署指南与 `wrangler.toml` 环境变量/Secrets/Cron 检查清单。
4. 回写 [`docs/spec/requirements.md`](./spec/requirements.md) 全部 `REQ-FB-*` 状态与验证证据。

---

## `../ciallo` 本地联调改动登记表

在开发过程中，凡是因 FlowBoard 实战暴露出的 `../ciallo` 框架问题或增强改动，统一记录于此以便追踪与回流发布：

| 日期 | 涉及 `ciallo` 模块 | 问题描述 / 改动摘要 | 状态 |
| :--- | :--- | :--- | :--- |
| 2026-12-08 | `packages/driver-sqlite` | 内嵌 `sqlite/sqlite3.c` 默认未开启 `SQLITE_ENABLE_FTS5`，导致创建 `task_search_fts` 报 `no such module: fts5`；已在 `sqlite3.c` 顶部补充 `#define SQLITE_ENABLE_FTS5 1` 与 D1 保持能力对齐 | 已修改并验证通过（`driver-sqlite` 10/10） |
| 2026-12-08 | `packages/ciallo/core` | `App::post_typed` / `put_typed` / `patch_typed` 在 `Req = @schema.NoContent` 时仍强制调用 `ctx.json_as()` 校验 `Content-Type: application/json`，导致标准空体 `POST` 返 `415`；已抽公共 `App::body_typed_route` 对 `ciallo.NoContent` 跳过 JSON body 校验并移除 OpenAPI `requestBody` | 已修改并验证通过（`ciallo/core` 31/31） |
| 2026-12-08 | `packages/adapter-js` | 1) `fetch_bridge.mbt` 将 `@http.Body::Stream` 的 `@js_async.JsReadableStream::new_pipe()` + `waitUntil` 后台泵改为直接基于 `ReadableStream({ pull, cancel })` 的拉模式桥接，修复 Cloudflare `workerd` 流式 SSR 抛出 `Uncaught TypeError: Unable to enqueue` / 请求挂起 `500`；2) 在 `js_make_bytes_response` / `js_make_stream_response` 中检测到响应已携带 `content-encoding` 时自动附加 `{ encodeBody: "manual" }`，防止 `workerd` 对预压缩响应二次 gzip 或对 `Accept-Encoding: identity` 误剥离响应头 | 已修改并验证通过（`adapter-js` JS 11/11、`wrangler dev` `workerd` 实机通过） |
