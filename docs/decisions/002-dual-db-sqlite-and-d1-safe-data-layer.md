# ADR-002：Native SQLite WAL + Cloudflare D1 双引擎同构与 D1-Safe 事务纪律

- **状态**：Accepted
- **日期**：2026-12-08
- **关联需求**：`REQ-FB-INFRA-02`、`REQ-FB-INFRA-03`、`REQ-FB-INFRA-04`

## 背景

`unmbt/ciallo-driver-sqlite`（Native WAL 连接池）与 `unmbt/ciallo-driver-d1`（Cloudflare D1 HTTP/RPC 绑定）虽同属 `@dialect.DialectKind::Sqlite`，但存在三处本质差异：
1. Native SQLite 驱动是进程级单例，而 Cloudflare D1 的 `D1Database` 句柄来自每次 `fetch(req, env, ctx)` 的请求级 `JsEnv`；
2. `D1Tx` 采用 `db.batch(...)` 缓冲批提交，驱动显式拒绝事务内 `RETURNING`（`D1_WRITE_QUERY_IN_TX_UNSUPPORTED`）与写后读（`D1_INTERACTIVE_TX_UNSUPPORTED`），且批提交前 `execute()` 返回占位 `rows_affected = 0L`；
3. Cloudflare D1 强制单条 SQL 绑定参数硬上限为 `100`。

## 决策

1. **请求级 `Db` 统一经 `ctx.require(@orm_plugin.db_key)` 注入**：Native 经 `@orm_plugin.bundle(db)` 注入，CF 经 `to_fetch_handler(app, env_mapper=...)` 每请求绑定到 `Env`，借助 `Context::require` 与 `SsrBundle` `loopback_fetch` 透传机制实现业务代码零差异。
2. **全表采用应用层生成 ULID（`unmbt/ciallo-id`）作为 `TEXT` 主键**：彻底消除对 `AUTOINCREMENT + RETURNING` 的依赖，使多表写入（新建任务+负责人+标签+动态、非空列迁移、成员交接）均能以纯写 `db.transaction` 原子批提交。
3. **CAS 单句直写原则**：需要依据 `rows_affected` 判断并发命中的乐观锁更新或编辑锁抢占，采用单条原子 SQL 直接在 `db` 上执行（或写后复读 token 确认），不依赖 `D1Tx::execute` 返回值。
4. **80 参数分片 + 测试层 D1 守卫代理**：仓储层所有批量操作与 `IN (...)` 查询固定按 ≤80 参数分片；测试套件内置模拟 D1 约束代理在本地 `moon test` 阶段即拦截违规 SQL。
5. **DDL 迁移单一事实源**：`migrations/*.sql` 同时服务 Native `ciallo-migrate` 与 Cloudflare `wrangler d1 migrations apply`。

## 影响与约束

- **收益**：一套仓储代码在 Native SQLite 与 Cloudflare D1 上语义 100% 等价，消除「本地过、线上 CF 挂」的高危隐患。
- **约束**：新增任意仓储方法前必须通过 D1 守卫代理测试。
