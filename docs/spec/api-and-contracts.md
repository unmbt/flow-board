# FlowBoard 接口契约与协议规范（API & Contracts）

- **状态**：Accepted
- **日期**：2026-12-08
- **OpenAPI 基线**：所有 `/api/v1/*` 路由均使用 `unmbt/ciallo` `*_typed` 强类型路由注册，并以 `packages/contract/*.mbt` 的 `#ciallo.schema` 结构体作为唯一事实源。

---

## 1. 通用协议约定

1. **基础路径**：`/api/v1`；SSR 内部环回统一经 `http://ciallo.internal/api/v1/*`。
2. **认证与 CSRF**：
   - 登录态由 `SessionBundle` 签发的加密 `HttpOnly; SameSite=Lax` Cookie 维持；
   - 所有非幂等写方法（`POST` / `PUT` / `PATCH` / `DELETE`）受 `CsrfBundle` 保护，客户端随请求携带 `X-CSRF-Token`；
   - 受保护路由返回 `Cache-Control: no-store`。
3. **三态 PATCH 规范**：所有 `PATCH` 请求 DTO 中可被「清空置空」的字段（如 `due_at`、`wip_limit`、`planned_today_date`）必须使用 `@schema.Nullable[T]`（区分「未传字段不修改」「显式传 `null` 清空」「传具体值更新」）。
4. **标准错误格式（RFC 9457 `application/problem+json`）**：

| HTTP 状态 | `code` | 触发场景与 `extensions` 契约 |
| :--- | :--- | :--- |
| `400` | `BAD_REQUEST` | JSON 语法破损、不合法 MIME/附件超限 |
| `401` | `UNAUTHORIZED` | 未登录或 Session 过期 |
| `403` | `FORBIDDEN` | 越权访问私人清单或违反 4 级 RBAC 权限矩阵 |
| `404` | `NOT_FOUND` | 资源不存在或已彻底删除（私人空间对他人也返回 404/403 不泄露存在性） |
| `409` | `OPTIMISTIC_LOCK_CONFLICT` | 任务 `version` 过期；`extensions: { current_version, server_task }` |
| `409` | `COLUMN_NOT_EMPTY` | 删除非空分栏未指定 `migrate_to_column_id`；`extensions: { task_count }` |
| `409` | `MEMBER_HAS_ACTIVE_TASKS` | 移出/退出成员名下有未完成负责任务且未传 `handover_mode`；`extensions: { active_task_count }` |
| `422` | `VALIDATION_ERROR` | `#ciallo.schema` 字段校验失败（返回 `errors: ValidationIssue[]`） |
| `423` | `EDIT_LOCK_HELD` | 描述编辑锁被他人持有；`extensions: { holder_user_id, holder_name, expires_at }` |

---

## 2. REST API 路由契约全景

### 2.1 认证、引导与工作台初始化

| Method & Path | 权限 | 用途 | 关键请求/响应摘要 |
| :--- | :--- | :--- | :--- |
| `POST /api/v1/auth/register` | 公开 | 注册并原子初始化 Inbox + 4 条引导卡示例项目 | `{ email, password, display_name, timezone? }` → `201 UserProfile` + Set-Cookie |
| `POST /api/v1/auth/login` | 公开 | 登录并轮换 Session ID | `{ email, password }` → `200 UserProfile` + Set-Cookie |
| `POST /api/v1/auth/logout` | 登录后 | 销毁 Session | `204 No Content` |
| `GET /api/v1/bootstrap` | 登录后 | 工作台首屏聚合（SSR 必调） | 返回 `{ user, csrf_token, counts: { inbox, today, upcoming, unread_notifications }, private_lists, shared_projects }` |
| `PATCH /api/v1/me` | 登录后 | 更新昵称、头像配色、时区 | `UpdateProfileReq` → `UserProfile` |

### 2.2 个人效能聚合视图

| Method & Path | 权限 | 用途 | 关键 Query / 行为 |
| :--- | :--- | :--- | :--- |
| `GET /api/v1/views/inbox` | 登录后 | 获取本人收集箱全部活跃任务 | 返回 `{ project, columns, tasks }` |
| `GET /api/v1/views/today` | 登录后 | 今日聚焦跨项目自动聚合 | `?date=YYYY-MM-DD`；返回 `{ overdue_tasks, today_due_tasks, planned_today_tasks }`（含每条任务所属 `project` 摘要） |
| `GET /api/v1/views/upcoming` | 登录后 | 未来 7 天及远期时间轴分组 | `?from_date=YYYY-MM-DD&days=14` |
| `GET /api/v1/views/created-by-me` | 登录后 | 我创建的任务汇总 | `?project_id=&include_completed=false&cursor=&limit=50` |

### 2.3 项目（私人清单 & 共享项目）、模板与侧边栏

| Method & Path | 权限 | 用途 | 关键契约 |
| :--- | :--- | :--- | :--- |
| `GET /api/v1/templates` | 登录后 | 获取 4 套内置项目模板元信息 | `agile` / `marketing` / `content` / `blank` |
| `POST /api/v1/projects` | 登录后 | 新建私人清单或共享项目（可选模板） | `{ kind: "private"|"shared", name, color?, announcement?, default_view?, template_key? }` → `201 ProjectDetail` |
| `GET /api/v1/projects/:project_id/board` | `Viewer+` | 获取完整项目画布（列 + 活跃任务 + 成员 + 标签 + 在线人数） | 支持 `?only_mine=&only_overdue=&assignee_id=&priority=&tag_id=&hide_completed=&sort=`；`is_done_column` 列默认只返回近 7 天完成卡片 + `older_done_count` |
| `GET /api/v1/projects/:project_id/archived-done` | `Viewer+` | 分页展开「7 天前更早已完成」折叠任务 | `?cursor=&limit=30` → `CursorPage[TaskCardDto]` |
| `PATCH /api/v1/projects/:project_id` | `Owner` | 修改项目名/公告/色标/默认视图/`viewer_can_comment` | `UpdateProjectReq` → `ProjectSummary` |
| `PATCH /api/v1/projects/:project_id/preferences` | `Viewer+` | 更新当前用户的星标、置顶与左侧拖拽排序 | `{ is_starred?, is_pinned?, sidebar_position? }` |
| `POST /api/v1/projects/:project_id/transfer-ownership` | `Owner` | 移交项目所有权给既有成员 | `{ new_owner_user_id }` → `200` |
| `DELETE /api/v1/projects/:project_id` | `Owner` | 软删除项目进入 30 天回收站（禁止删 `inbox`） | `200 { deleted_at, undo_deadline_ms }` |

### 2.4 工作流分栏与公共标签库

| Method & Path | 权限 | 用途 | 关键契约 |
| :--- | :--- | :--- | :--- |
| `POST /api/v1/projects/:project_id/columns` | `Admin+` | 新增看板列 | `{ name, color?, wip_limit?, after_column_id? }` → `201 ColumnDto` |
| `PATCH /api/v1/columns/:column_id` | `Admin+` | 重命名、改色、改 `wip_limit`（可清空）、横向调序 | `{ name?, color?, wip_limit?: Nullable[Int32], position? }` |
| `DELETE /api/v1/columns/:column_id` | `Admin+` | 删除分栏（非空强制迁移保护） | `?migrate_to_column_id=...`；非空未传返 `409 COLUMN_NOT_EMPTY` |
| `POST /api/v1/projects/:project_id/tags` | `Admin+` | 创建项目彩色标签 | `{ name, color }` → `201 TagDto` |
| `PATCH /api/v1/tags/:tag_id` / `DELETE /api/v1/tags/:tag_id` | `Admin+` | 编辑/删除标签 | — |

### 2.5 任务卡片、拖拽流转、批量操作与撤销

| Method & Path | 权限 | 用途 | 关键契约 |
| :--- | :--- | :--- | :--- |
| `POST /api/v1/projects/:project_id/tasks` | `Member+` | 1 秒极速新建（支持最小仅传 `title`） | `{ title, column_id?, priority?, due_at?, assignee_ids?, tag_ids?, planned_today_date?, insert_at?: "top"|"bottom" }` → `201 TaskCardDto` |
| `GET /api/v1/tasks/:task_id` | `Viewer+` | 获取任务完整详情（供右侧抽屉） | 返回 `{ task, subtasks, attachments, comments, activities, edit_lock }` |
| `PATCH /api/v1/tasks/:task_id` | `Member+` | 更新标题/描述/属性/截止日/加入今日计划/负责人/标签 | 必传 `version`（乐观锁）；若修改 `description_md` 且他人持有有效 `edit_lock` 返 `423 EDIT_LOCK_HELD` |
| `POST /api/v1/tasks/:task_id/toggle-complete` | `Member+` | 勾选完成 / 取消勾选（双向联动 `已完成` 列） | `{ completed: Bool, version: Int32 }`；勾选记 `prev_column_id` 并入 `is_done_column` 顶部，取消退回原列，被他人退回时发 `reopened` 通知 |
| `POST /api/v1/tasks/:task_id/move` | `Member+` | 同列/跨列拖拽，或跨空间转移（私人→共享） | `{ target_project_id?, target_column_id, before_task_id?, after_task_id?, version }`；跨空间校验目标项目 `Member+` 权限并写审计日志 |
| `POST /api/v1/tasks/:task_id/archive` | `Member+` | 归档任务（5 秒内可撤销） | `{ archived: Bool }` |
| `DELETE /api/v1/tasks/:task_id` | `Member`(自建) / `Admin+` | 软删除进入 30 天回收站 | 返回 `{ task_id, deleted_at }`（5 秒撤销直接调 `/restore`） |
| `POST /api/v1/tasks/:task_id/restore` | `Member`(自建) / `Admin+` | 从回收站/撤销条原位恢复任务 | 恢复 `deleted_at = null`，若原列已删则回退至项目首个非完成列 |
| `POST /api/v1/tasks/batch` | 按任务各自校验 | 多选批量操作（服务端自动按 D1 ≤80 参数分片） | `{ task_ids: Array[String], op: Assign | ShiftDueDays(Int32) | MoveColumn(String) | AddTags | Archive }` |

### 2.6 子任务、附件、评论与动态

| Method & Path | 权限 | 用途 | 关键契约 |
| :--- | :--- | :--- | :--- |
| `POST /api/v1/tasks/:task_id/subtasks` | `Member+` | 添加子任务 | `{ title }` → `201 SubtaskDto` |
| `PATCH /api/v1/subtasks/:subtask_id` / `DELETE` | `Member+` | 勾选/改名/排序/删除子任务 | 同步更新 FTS5 |
| `POST /api/v1/tasks/:task_id/attachments` | `Member+` | `multipart/form-data` 上传图片/文件（`MultipartReader` 流式限额 ≤10MB） | 写入 `BlobStore` + `attachments` 表 → `201 AttachmentDto` |
| `GET /api/v1/attachments/:attachment_id/download` | `Viewer+` | 鉴权下载/预览附件 | 流式返回并附 `X-Content-Type-Options: nosniff` |
| `DELETE /api/v1/attachments/:attachment_id` | 上传者 / `Admin+` | 删除附件及底层 Blob | `204` |
| `POST /api/v1/tasks/:task_id/comments` | `Member+` 或允许评论的 `Viewer` | 发表评论（支持 `@提及` 与关联附件） | `{ body_md, mentioned_user_ids?, attachment_ids? }`；自动给被 `@` 成员写 `mentioned` 通知 + 更新 FTS5 |

### 2.7 多用户协作、邀请、在场与编辑锁、通知、搜索与回收站

| Method & Path | 权限 | 用途 | 关键契约 |
| :--- | :--- | :--- | :--- |
| `GET /api/v1/projects/:project_id/members` | `Viewer+` | 获取成员列表、有效邀请链接与待审批申请 | `Admin+` 可见邀请链接与待审批队列 |
| `POST /api/v1/projects/:project_id/invites` | `Admin+` | 邮箱邀请或生成/重置分享链接 | `{ kind: "email"|"link", target_email?, preset_role, requires_approval, expires_in_hours? }` |
| `GET /api/v1/invites/:token/preview` | 公开 | 邀请落地页预览项目名与预设角色 | 不泄露项目任务内容 |
| `POST /api/v1/invites/:token/accept` | 登录后 | 接受邀请（若需审批则进入 `pending` 队列） | 返回 `{ status: "joined"|"pending_approval", project_id }` |
| `POST /api/v1/projects/:project_id/join-requests/:req_id/review` | `Admin+` | 审批通过/拒绝加入申请 | `{ approve: Bool }` |
| `PATCH /api/v1/projects/:project_id/members/:user_id` | `Admin+` | 调整成员角色（`Admin` 不可改动 `Owner`） | `{ role }` |
| `DELETE /api/v1/projects/:project_id/members/:user_id` | `Admin+` 或本人退出 | 移出成员 / 主动退出（带未完成任务交接防呆） | `{ handover_mode?: "reassign"|"unassign", reassign_to_user_id? }`；未完成 > 0 且未传返 `409 MEMBER_HAS_ACTIVE_TASKS` |
| `POST /api/v1/projects/:project_id/sync` | `Viewer+` | **MVP 合并轮询**：续租本人在线心跳 + 拉取增量变更与在线成员 | `{ active_task_id?, since_updated_at_ms? }` → `{ server_time_ms, online_members, changed_tasks, deleted_task_ids, active_locks }` |
| `POST /api/v1/tasks/:task_id/edit-lock/acquire` | `Member+` | 聚焦描述框抢占编辑锁（TTL 45s） | `{ lease_token }` → `200 EditLockDto` 或 `423 EDIT_LOCK_HELD` |
| `POST /api/v1/tasks/:task_id/edit-lock/renew` | `Member+` | 每 15s 续租编辑锁 | `{ lease_token }` → `200 { renewed: Bool, expires_at }` |
| `POST /api/v1/tasks/:task_id/edit-lock/release` | `Member+` | 失焦保存立即释放编辑锁 | `{ lease_token }` → `204` |
| `GET /api/v1/search` | 登录后 | 全局瞬时搜索（FTS5 跨有权项目） | `?q=...&project_id=&assignee_id=&limit=30` |
| `GET /api/v1/notifications` / `POST /read` | 登录后 | 获取通知列表 / 标记单条或全部已读 | — |
| `GET /api/v1/projects/:project_id/trash` | `Admin+` | 查询项目 30 天回收站（可按删除人/时间筛选） | 支持恢复已删任务或已删项目 |

---

## 3. 核心 `#ciallo.schema` DTO 设计规范示例

在 `packages/contract` 中严格遵守 MoonBit `v1.0.0-rc1+` 规范（`Int32`、`@schema.Nullable[T]`、`@schema.Int64String`）：

```moonbit
///|
#ciallo.schema
pub(all) struct TaskCardDto {
  id : String
  project_id : String
  column_id : String
  title : String
  has_description : Bool
  priority : Int32               // 1..4
  due_at_ms : @schema.Nullable[@schema.Int64String]
  planned_today_date : @schema.Nullable[String]
  completed_at_ms : @schema.Nullable[@schema.Int64String]
  position : String
  version : Int32
  subtask_done : Int32
  subtask_total : Int32
  comment_count : Int32
  assignees : Array[UserBriefDto]
  tags : Array[TagDto]
}

///|
#ciallo.schema
pub(all) struct UpdateTaskReq {
  version : Int32
  title : String?
  description_md : String?
  lease_token : String?
  priority : Int32?
  due_at_ms : @schema.Nullable[@schema.Int64String]?
  remind_at_ms : @schema.Nullable[@schema.Int64String]?
  planned_today_date : @schema.Nullable[String]?
  assignee_ids : Array[String]?
  primary_assignee_id : @schema.Nullable[String]?
  tag_ids : Array[String]?
}
```

> **说明**：`T?` 在 `UpdateTaskReq` 中表示字段可省略（`PATCH` 不修改该列）；`@schema.Nullable[T]` 允许显式传 `null` 将数据库字段置空。所有 DTO 经 `ciallo-gen schema` 生成零反射校验器，且 `OpenAPI 3.1` 经 `ciallo-gen eden --target ts` 输出强类型 TypeScript 定义供 `frontend/` 直接消费。
