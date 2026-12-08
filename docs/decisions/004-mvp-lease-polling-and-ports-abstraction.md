# ADR-004：MVP 阶段采用 D1 租约表 + 轻量轮询实现在场/编辑锁并预留 `RealtimeHub` 端口

- **状态**：Accepted
- **日期**：2026-12-08
- **关联需求**：`REQ-FB-COLLAB-05`

## 背景

PRD 要求共享项目具备两项多人协作实时感知：
1. 项目头部成员头像组展示当前在线成员（绿色呼吸亮环）；
2. 多人打开同一任务卡片时，正在编辑正文描述的成员持有临时锁，他人看到「XXX 正在编辑此描述…」且只读，失焦保存后立即解锁并刷新最新内容。

在 Native 进程内可直接用内存 WebSocket 房间实现，但在 Cloudflare Workers 无状态 Isolate 环境下，跨实例 WebSocket 房间必须引入 Durable Objects（增加部署配置复杂度与额外计费项）。

## 决策

1. **在 `packages/ports` 抽象 `RealtimeHub` Trait**，隔离业务层与底层通信机制。
2. **MVP 阶段双端共享 `SqlLeaseRealtimeHub`**：
   - 通过 `presence_leases`（TTL 30s）与 `edit_locks`（TTL 45s，原子 `UPSERT` 抢锁）落盘至 SQLite / D1；
   - 共享项目可见标签页每 10~12 秒发起一次合并请求 `POST /api/v1/projects/:id/sync`，同步续租在线心跳并增量拉取变更任务、在线成员与当前活跃编辑锁；
   - 聚焦描述编辑框时立即调用 `/edit-lock/acquire`，每 15 秒续租，失焦保存后立即 `/edit-lock/release`。
3. **二期平滑升级路径**：未来需要亚秒级协同推送时，Native 实现 `WsRealtimeHub`（基于 `App::ws`），Cloudflare 实现 `DoRealtimeHub`（基于 Durable Objects），上层 Service 与数据库主表零破坏性改造。

## 影响与约束

- **收益**：MVP 首期零额外 Cloudflare 付费依赖，Native SQLite 与 CF D1 行为完全一致，快速打通多人协作防覆盖闭环。
- **约束**：在线状态与看板跨人刷新存在最多 10~12 秒可见延迟（描述编辑锁抢占/释放为实时即时请求，无轮询延迟）。
