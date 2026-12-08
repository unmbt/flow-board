# FlowBoard SDD 开发规范（Specification-Driven Development）

- **状态**：Accepted
- **日期**：2026-12-08
- **适用范围**：`unmbt/flow-board` 全部后端 MoonBit 包、前端 React 19 / Vinext 代码、数据库迁移脚本及与 `../ciallo` 的联调改动。

---

## 1. SDD 核心原则与追踪链路

FlowBoard 沿用 `@unmbt/ciallo` 的规格驱动开发范式：**规格、契约、DDL 与测试先于业务实现，文档与代码强绑定**。

```text
PRD (docs/prd.md)
  ──▶ 需求规格 (docs/spec/requirements.md : REQ-FB-*)
  ──▶ 架构与契约 (docs/spec/architecture.md & api-and-contracts.md + ADR-*)
  ──▶ 数据库迁移 & #ciallo.schema DTO & OpenAPI/Eden SDK
  ──▶ 业务实现 (packages/* + frontend/*)
  ──▶ 契约测试 + D1 守卫测试 + 前端 E2E + 双端门禁
```

每个实现切片必须回答四个问题：
1. **边界**：涉及哪些 `REQ-FB-*`、权限角色（`Owner`/`Admin`/`Member`/`Viewer`）与跨端端口（SQLite/D1、FS/R2）？
2. **成功契约**：HTTP 状态码、JSON Schema、数据库变更与 UI 状态是什么？
3. **异常与防呆**：越权、422 校验失败、乐观锁冲突、非空列删除、成员离场交接、编辑锁被占、D1 参数超限时如何收口？
4. **验证证据**：由哪条测试文件与门禁命令证明其在 Native 与 Cloudflare 均成立？

---

## 2. 五步交付节奏

每个 Phase / Feature 必须按以下五步串行推进：

1. **冻结规格与契约**：确认 `docs/spec/requirements.md` 中对应 `REQ-FB-*` 的验收标准，核对 `api-and-contracts.md` 路由/DTO 与 `migrations/*.sql`。若改动既定架构决策，先在 `docs/decisions/` 新增递增编号 ADR。
2. **契约与代码生成先落盘**：先编写 `packages/contract` 的 `#ciallo.schema` 结构体与 `migrations/*.sql`，运行 `ciallo-gen schema` 生成 `*.schema.gen.mbt`；路由签名完成后导出 `openapi.json` 并运行 `ciallo-gen eden --target ts` 更新 `frontend/lib/api.client.ts`。
3. **纯域逻辑 + 仓储双库测试先行**：
   - 先为 `packages/domain`（RBAC 矩阵、LexoRank、行内快捷语法校验、状态流转）编写纯同步单元测试；
   - 为 `packages/repo` / `packages/service` 编写内存 SQLite 测试 + **D1 守卫代理测试**（拦截事务内 `RETURNING`、写后读、>100 参数）。
4. **前端 SSR + 交互实现与联调**：严格通过自动生成的 `api.client.ts` 与后端交互；SSR 数据加载走 `http://ciallo.internal/api/v1/*`，浏览器交互走相对路径 `/api/v1/*`。
5. **门禁验证与证据回写**：跑完本阶段门禁命令后，回写 `docs/spec/requirements.md` 的状态为 `Implemented` 并填入测试路径/证据。

---

## 3. MoonBit `v1.0.0-rc1+` 强制工程红线

所有 `.mbt`、`moon.work`、`moon.mod`、`moon.pkg` 文件必须严格遵守与 `unmbt/ciallo` 一致的最新工具链规范：

| 维度 | 强制正确写法 | 严禁写法 |
| :--- | :--- | :--- |
| **清单与目标** | 使用 `moon.work` / `moon.mod` / `moon.pkg` 新版 DSL；`supported_targets` 写显式白名单（`"-all+native+js"`、`"-all+native"`、`"-all+js"`）；Native 入口声明 `pkgtype(kind: "executable")`，CF Worker 入口声明 `pkgtype(kind: "foreign_library")` + `link: { "js": { "format": "esm" } }` + `#export_name(...)` | 禁止创建 `moon.mod.json` / `moon.pkg.json`；禁止废弃的 `is-main`、`link.js.exports`；禁止写隐式 `"+native+js"` |
| **规范类型名** | 统一使用 `Int32`、`UInt32`、`T?`；状态码/端口/页码/优先级/毫秒超时用 `Int32`；时间戳（Unix ms）与字节数用 `Int64`（DTO 对外序列化用 `@schema.Int64String` 或明确在安全整型范围的毫秒字段）；JSON 可空更新（PATCH 三态）统一用 `@schema.Nullable[T]`；二进制用 `@schema.Base64Bytes` | 禁止在源码/DTO 写 `Int`/`UInt`/`Option[T]`；禁止 `impl Schema for T?` 或裸 `Bytes`；禁止 `.query[Q]()` turbofish（改用 `.with_query((None : Q?))`） |
| **构造器与派生** | 构造器写 `pub fn Type::Type(...) -> Type`；前置 `#derive(...)`；可演进枚举标 `#non_exhaustive`；Trait 与 `impl` 方法带 `fn`；公开类型需点号调 Trait 方法时补 `pub extend`；测试断言优先 `debug_inspect` | 禁止后置 `derive(...)`；禁止 `pub(open) struct`；禁止保留字 `override` 作变量名（改用 `allow_override`） |
| **错误与 HTTP 状态码** | 业务错误统一抛 `@ciallo.HttpError`（带 `#callsite` 辅助函数，如 `HttpError::forbidden(...)`、`HttpError::custom(status=409, ...)`）；语法错误 `400`，参数/Schema 校验失败 `422`，冲突/防呆拦截 `409`，编辑锁占用 `423`，数据层异常交由 `@orm_plugin.data_error_mapper` 统一输出 RFC 9457 `application/problem+json` | 禁止在生产响应中泄露 `source_loc` 或底层 SQL 语句；禁止用 `abort`/`panic` 处理可预期业务错误 |
| **跨目标纯净度** | `packages/*` 业务核**严禁**出现 `#cfg(target=...)`，严禁导入 `ciallo-native`、`ciallo-js`、`ciallo-driver-sqlite`、`ciallo-driver-d1`、`ciallo-ssr-qjs`、`core/async/js_async` | 禁止任何平台专有驱动/FFI 反向渗入 `packages/*` |
| **警告与格式** | 严格通过 `moon fmt --check` 与 `moon check --deny-warn`；禁止全局关闭 `-unused_package`；仓库根配 `.gitattributes` 锁定 LF 行尾 | 禁止跳过 `--deny-warn` 或提交未格式化的 `.mbt` / `CRLF` 的 `.mbti` |

---

## 4. D1-Safe 数据层铁律（Native SQLite 与 CF D1 同构红线）

由于 Cloudflare D1 的 [D1Tx](../../ciallo/packages/driver-d1/d1_driver.mbt) 采用 `db.batch(...)` 缓冲批提交，所有 `packages/repo` 与 `packages/service` 代码必须无条件遵守：

1. **禁止自增主键 + `RETURNING`**：全部实体主键使用 `unmbt/ciallo-id` 在应用层生成 **ULID（26 字符 `TEXT`）**，按时间有序且无需写后读回 ID。
2. **禁止在 `db.transaction(tx => ...)` 中使用 `insert_returning`/`update_returning`/`delete_returning`**：D1 驱动会在运行时直接抛出 `D1_WRITE_QUERY_IN_TX_UNSUPPORTED`。
3. **禁止事务内「写后读」**：一旦在 `tx` 中执行过任何写操作，严禁再调用 `tx.find_*`/`tx.query_rows`（D1 抛出 `D1_INTERACTIVE_TX_UNSUPPORTED`）。所有读取、权限检查、非空列检查必须在进入写操作之前完成。
4. **单条 SQL 绑定参数 ≤ 80（留余量低于 D1 100 上限）**：批量操作（多选批量更新、`IN (...)` 预加载、标签批量绑定）必须分片执行，禁止将前端传入的任意长度 ID 数组直接拼成单条 `IN (?, ?, ...)`。
5. **禁止全局缓存 `Db` 句柄**：业务代码一律通过 `ctx.require(@orm_plugin.db_key)` 获取当次请求上下文绑定的 `Db`（Native 来自全局池 + 请求追踪包装，CF 来自每次 `fetch` 的 `env.DB` 绑定）。
6. **并发写用 `version` 乐观锁**：任务编辑、描述保存、排序更新必须带 `WHERE id = ? AND version = ?`，并在写前/写后检查或统一由单条非事务条件 `UPDATE` 检查 `rows_affected == 1`（注意：`D1Tx::execute` 批提交期间返回占位 `0L`，因此**需要精确判断 `rows_affected` 的单表条件更新（如抢占编辑锁、乐观锁单行更新）应直接走单语句 `db.update(...)` 而非包进 `D1Tx`**，多表原子写再走 `db.transaction(...)`！）。
   > **关键提示**：这一条尤为重要——在 `D1Tx` 中 `execute()` 只是入队等待 `commit()` 批发送，提交前返回的 `rows_affected` 为 `0L`。凡需依据 `rows_affected` 判断 CAS/乐观锁是否命中的操作，要么作为单条原子 SQL 直接在 `db` 上执行（无需事务包装），要么在写入后通过读回版本号/锁持有者二次确认。

---

## 5. 前端 React 19 / Vinext WinterTC 约束

为保证同一份前端 SSR 产物既能在 **Native QuickJS-NG（`ciallo-ssr-qjs`）** 又能在 **Cloudflare Workers 原生 V8** 零报错运行：

1. **严格 WinterTC 运行时**：Server Component / SSR 路径禁止使用 Node 专有运行时 API（`fs`、`child_process`、`net`、`os`）；`node:async_hooks` 仅允许使用 `AsyncLocalStorage`（QuickJS-NG 与 Cloudflare Workers 均原生提供）。参考 [`examples/fullstack-vinext/vite.config.ts`](../../ciallo/examples/fullstack-vinext/vite.config.ts) 配置构建期虚拟 Shim 与 `platform: "neutral"`。
2. **双态 Fetch 封装**：
   - SSR 阶段（服务端）：`api.client.ts` 的 `baseUrl` 指向 `"http://ciallo.internal"`，所有请求零网络走内存环回，自动继承用户 Cookie。
   - 浏览器阶段（客户端）：`baseUrl` 为 `""`（同源相对路径），自动携带 HttpOnly Session Cookie + CSRF Header（`X-CSRF-Token`）。
3. **禁止缓存登录态页面**：`/app/*` 一律配置 `SsrRouteRule::dynamic`，且 SSR 内调 API 响应头明确携带 `Cache-Control: no-store`。
4. **客户端组件边界清晰**：拖拽（`dnd-kit` / `@atlaskit/pragmatic-drag-and-drop`）、富文本编辑器、键盘快捷键监听、弹窗/抽屉交互全部隔离在 `"use client"` 组件中，服务端仅负责路由鉴权校验、首屏数据预取与稳定 HTML 壳渲染，杜绝 Hydration Mismatch（日期格式化统一携带用户时区或固定 UTC+偏移策略）。

---

## 6. 与 `../ciallo` 本地联调修改协同规范

本项目通过 `moon.work` 直接引用 `../ciallo/packages/*`，遇到框架 Bug 或能力缺口时遵循以下纪律：

1. **先定位归属**：区分是 `flow-board` 使用姿势问题，还是 `ciallo` 框架层真实缺陷/缺口。
2. **最小合规改动**：若确需修改 `../ciallo`，必须遵守 [`../ciallo/AGENTS.md`](../../ciallo/AGENTS.md) 的全部规范（Tier 0/1 零第三方依赖、不破坏公开契约、补齐单元测试与 `moon check --deny-warn`）。
3. **跨仓记录**：任何为 `flow-board` 做的 `ciallo` 改动，须在 `../ciallo` 侧独立提交（并按需记录 `.changeset/*.md`），同时在 `flow-board/docs/plan.md` 的风险与依赖日志中登记对应修改点。

---

## 7. 提交前统一门禁清单

```powershell
# 1. 格式与零警告静态检查（双目标）
moon fmt --check
moon check --target native --deny-warn
moon check --target js --deny-warn

# 2. 后端契约与 D1 守卫测试
moon test --target native
moon test --target js

# 3. 契约生成物漂移检查
# (Phase 1 脚手架落盘后由 scripts/verify-contracts.mjs 统一驱动)
# - ciallo-gen schema --check
# - openapi.json 快照比对 + ciallo-gen eden --target ts --check

# 4. 前端类型检查与构建 + Native 单二进制打包幂等校验
bun run --cwd frontend typecheck
bun run --cwd frontend build
# ciallo-qjs-pack --check (Native 产物幂等校验)

# 5. 双端冒烟（Phase 2+ 起）
# - Native: 启动单二进制 + SQLite 跑 E2E
# - Cloudflare: wrangler dev (本地 Miniflare D1 + R2) 跑同套 E2E
```
