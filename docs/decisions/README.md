# FlowBoard 架构决策记录（ADR 索引）

凡涉及模块拓扑、数据库双引擎、SSR 轨道选型、跨端能力抽象或协作协议的重大架构决策，均在此留档。修改已 `Accepted` 的 ADR 时，须新增递增编号的 ADR 并注明修订关系，严禁静默篡改历史决策。

| 编号 | 标题 | 状态 | 日期 |
| :--- | :--- | :--- | :--- |
| [ADR-001](./001-one-core-two-shells-and-local-ciallo-workspace.md) | 一核双壳分层与 `moon.work` 本地相对路径联调 `../ciallo` | Accepted | 2026-12-08 |
| [ADR-002](./002-dual-db-sqlite-and-d1-safe-data-layer.md) | Native SQLite WAL + Cloudflare D1 双引擎同构与 D1-Safe 事务纪律 | Accepted | 2026-12-08 |
| [ADR-003](./003-track-b-react-vinext-wintertc-ssr.md) | 采用轨道 B（React 19 + Vinext WinterTC）实现 Native QuickJS / CF 原生 V8 双端 SSR | Accepted | 2026-12-08 |
| [ADR-004](./004-mvp-lease-polling-and-ports-abstraction.md) | MVP 阶段采用 D1 租约表 + 轻量轮询实现在场/编辑锁并预留 `RealtimeHub` 演进端口 | Accepted | 2026-12-08 |
