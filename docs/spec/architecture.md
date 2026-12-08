# FlowBoard 系统架构与数据库设计

- **状态**：Accepted
- **日期**：2026-12-08
- **关联决策**：[ADR-001](../decisions/001-one-core-two-shells-and-local-ciallo-workspace.md)、[ADR-002](../decisions/002-dual-db-sqlite-and-d1-safe-data-layer.md)、[ADR-003](../decisions/003-track-b-react-vinext-wintertc-ssr.md)、[ADR-004](../decisions/004-mvp-lease-polling-and-ports-abstraction.md)

---

## 1. 总体分层与目录拓扑（一核双壳）

FlowBoard 严格将**平台无关业务核心**与**运行时适配壳**物理分离：

```mermaid
flowchart TB
  subgraph Client["浏览器 / 桌面优先自适应前端"]
    UI["React 19 Client Components\n(看板拖拽 / 右侧抽屉 / 快捷键 / 5秒撤销 / 轮询同步)"]
  end

  subgraph NativeShell["Native 生产单二进制 (cmd/server-native)"]
    N_HTTP["unmbt/ciallo-native\nHTTP Server + Graceful Drain"]
    N_SSR["unmbt/ciallo-ssr-qjs\nQjsSsrEngine (.rodata 字节码池)"]
    N_DB["unmbt/ciallo-driver-sqlite\nSQLite WAL (1 Writer + N Readers)"]
    N_PORTS["FsBlobStore + LeaseRealtimeHub\n+ Lifecycle Maintenance"]
  end

  subgraph CfShell["Cloudflare Workers (cmd/worker-cf)"]
    C_HTTP["unmbt/ciallo-js\nto_fetch_handler + to_scheduled_handler"]
    C_SSR["unmbt/ciallo-ssr\nJsNativeModuleEngine (原生 V8 ESM)"]
    C_DB["unmbt/ciallo-driver-d1\nPer-Request D1Driver (Buffered Batch)"]
    C_PORTS["R2BlobStore + LeaseRealtimeHub\n+ Cron Triggers"]
  end

  subgraph Core["零 #cfg 跨目标业务核 (-all+native+js)"]
    APP["packages/app\nCiallo 管线 + Session/CSRF + API + SsrBundle"]
    SVC["packages/service\n个人聚合 / 看板流转 / 批量 / 防呆 / 冷启动"]
    REPO["packages/repo\nD1-Safe ORM 仓储 + FTS5 + 租约表"]
    DOM["packages/domain & contract & ports\nRBAC 矩阵 / LexoRank / #ciallo.schema / Trait 端口"]
  end

  UI <-->|HTTPS / JSON / SSR HTML| N_HTTP
  UI <-->|HTTPS / JSON / SSR HTML| C_HTTP
  N_HTTP --> APP
  C_HTTP --> APP
  N_SSR <-->|http://ciallo.internal| APP
  C_SSR <-->|http://ciallo.internal| APP
  APP --> SVC --> REPO --> DOM
  N_DB -.注入 db_key.-> APP
  C_DB -.每请求 env_mapper 注入 db_key.-> APP
  N_PORTS -.实现 ports Trait.-> APP
  C_PORTS -.实现 ports Trait.-> APP
```

### 1.1 物理目录结构

```text
unmbt/flow-board/
├── .gitattributes                # 锁定 LF 行尾，保护 *.mbti 与脚本
├── moon.work                     # 根工作区：挂载 "." 与 ../ciallo/packages/*
├── moon.mod                      # 主模块 unmbt/flow-board，含 ciallo-gen 构建 rule
├── wrangler.toml                 # Cloudflare Workers + D1 + R2 + Cron 配置
├── migrations/                   # 统一 SQLite/D1 方言 DDL 迁移文件
│   ├── 0001_init_core.sql
│   ├── 0002_init_collab_and_fts.sql
│   └── 0003_init_leases.sql
├── packages/                     # 全部 supported_targets = "-all+native+js"，零 #cfg
│   ├── domain/                   # RBAC 矩阵、LexoRank、行内令牌校验、状态流转纯函数
│   ├── contract/                 # #ciallo.schema DTO + *.schema.gen.mbt + openapi 导出辅助
│   ├── ports/                    # BlobStore、RealtimeHub、PasswordHasher 端口 Trait + ContextKey
│   ├── repo/                     # D1-Safe 仓储实现 + D1 约束守卫测试代理（d1_guard_test.mbt）
│   ├── service/                  # 用例编排（auth/focus/project/task/collab/trash/maintenance）
│   └── app/                      # build_app(...)：中间件、API 子应用、SsrBundle（末尾挂载）
├── cmd/
│   ├── server-native/            # supported_targets = "-all+native", executable
│   │   ├── moon.pkg              # native-stub: ["qjs_bundle.gen.c"]
│   │   ├── main.mbt              # SQLite WAL + 自动迁移 + QjsSsrEngine/DevProxy + FsBlobStore
│   │   ├── fs_blob_store.mbt     # 本地磁盘附件存储实现
│   │   ├── qjs_bundle.gen.mbt    # 由 ciallo-qjs-pack 生成
│   │   ├── qjs_bundle.gen.c      # 由 ciallo-qjs-pack 生成
│   │   └── assets.gen.mbt        # 由 ciallo-qjs-pack --assets-only 生成
│   ├── server-js/                # supported_targets = "-all+js", Bun / Node.js 22.5+ 服务壳
│   │   ├── moon.pkg              # foreign_library (ESM)
│   │   ├── server.mbt            # @driver_sqlite (bun:sqlite/node:sqlite) + @ciallo_js.serve + FsAssetSource
│   │   ├── js_fs_blob_store.mbt  # node:fs/promises 本地附件存储
│   │   └── server.mjs            # Bun / Node CLI 入口（支持 --port/--db/--blobs/--assets）
│   └── worker-cf/                # supported_targets = "-all+js", foreign_library (ESM)
│       ├── moon.pkg
│       ├── worker.mbt            # #export_name("create_fetch"/"create_scheduled")：fetch + scheduled 处理器
│       ├── r2_blob_store.mbt     # Cloudflare R2 FFI 实现 BlobStore
│       ├── d1_env.mbt            # JsEnv -> EnvBuilder（提取 env.DB / env.BLOBS / secrets）
│       └── worker.mjs            # CF Worker ESM 入口，桥接 frontend/dist/server/index.js
├── frontend/                     # React 19 + Vinext (Vite 8) WinterTC 前端工程
│   ├── package.json
│   ├── vite.config.ts            # WinterTC 虚拟 Shim + platform: "neutral"
│   ├── lib/
│   │   ├── api.client.ts         # 由 ciallo-gen eden --target ts 自动生成
│   │   └── http.ts               # SSR (http://ciallo.internal) vs 浏览器 (同源+CSRF) 封装
│   └── app/                      # Vinext App Router（RSC 首屏预取 + Client 交互工作台）
├── scripts/
│   ├── gen-contracts.mjs         # ciallo-gen schema + openapi.json + ciallo-gen eden
│   ├── build-native.mjs          # 前端构建 + ciallo-qjs-pack + moon build --target native
│   ├── build-js.mjs              # 前端构建 + moon build cmd/server-js --target js --release
│   ├── build-cf.mjs              # 前端构建 + moon build cmd/worker-cf --target js --release
│   └── run-e2e.mjs               # 四运行时一致全链路 E2E（Native / Bun / Node / CF）
└── docs/
```

---

## 2. `moon.work` 与 `moon.mod` 本地相对路径联调基线

经 `moon 0.1.20261126` 实测验证，MoonBit `v1.0.0-rc1+` 新版 DSL **不在 `moon.mod` 中写 `{ path: ... }`**，而是通过根 `moon.work` 的 `members` 声明相对路径成员，由 `moon` 自动优先解析本地源码：

### `moon.work`（实测验证语法）

```moonbit
members = [
  ".",
  "../ciallo/packages/webstd",
  "../ciallo/packages/ciallo",
  "../ciallo/packages/adapter-native",
  "../ciallo/packages/adapter-js",
  "../ciallo/packages/data-core",
  "../ciallo/packages/orm",
  "../ciallo/packages/migrate",
  "../ciallo/packages/driver-sqlite",
  "../ciallo/packages/driver-d1",
  "../ciallo/packages/kit-id",
  "../ciallo/packages/kit-config",
  "../ciallo/packages/kit-problem",
  "../ciallo/packages/kit-log",
  "../ciallo/packages/kit-security",
  "../ciallo/packages/kit-actuator",
  "../ciallo/packages/kit-static",
  "../ciallo/packages/kit-compress",
  "../ciallo/packages/ssr",
  "../ciallo/packages/ssr-qjs",
  "../ciallo/packages/gen",
  "../ciallo/packages/testing",
]
```

### `moon.mod`（版本号与 `../ciallo/packages/*/moon.mod` 精确对齐）

```moonbit
name = "unmbt/flow-board"

version = "0.1.0"

private = true

supported_targets = "-all+native+js"

import {
  "unmbt/webstd@0.2.0",
  "unmbt/ciallo@0.3.0",
  "unmbt/ciallo-native@0.3.0",
  "unmbt/ciallo-js@0.3.0",
  "unmbt/ciallo-data@0.2.0",
  "unmbt/ciallo-orm@0.2.0",
  "unmbt/ciallo-migrate@0.2.0",
  "unmbt/ciallo-driver-sqlite@0.2.0",
  "unmbt/ciallo-driver-d1@0.2.0",
  "unmbt/ciallo-id@0.3.0",
  "unmbt/ciallo-config@0.3.0",
  "unmbt/ciallo-problem@0.3.0",
  "unmbt/ciallo-log@0.3.0",
  "unmbt/ciallo-security@0.3.0",
  "unmbt/ciallo-actuator@0.3.0",
  "unmbt/ciallo-static@0.3.0",
  "unmbt/ciallo-compress@0.3.0",
  "unmbt/ciallo-ssr@0.3.0",
  "unmbt/ciallo-ssr-qjs@0.3.0",
  "unmbt/ciallo-testing@0.3.0",
}

rule(
  name: "ciallo_schema",
  command: "moonrun ../ciallo/_build/wasm/debug/build/unmbt/ciallo-gen/cmd/ciallo-gen/ciallo-gen.wasm schema $input -o $output",
)
```

> **联调收益**：直接编辑 `../ciallo/packages/*` 的任意 `.mbt` 文件后，在 `flow-board` 执行 `moon check` / `moon test` 立即生效，无需发版或重新下载。

---

## 3. Ciallo 请求管线与安全编排

严格遵守 `ciallo` ADR-017/018 的**词法挂载顺序铁律**（保证 `SsrBundle` 注册的 `App::fallback` 完整快照前置安全与会话钩子）：

```text
Request 进入
  │
  ▼ [Stage 1: Global Bundles — 必须最先注册]
  1. ActuatorBundle     (/healthz, /readyz)
  2. CompressBundle     (Gzip/Deflate 流式压缩 + 抗 BREACH)
  3. HelmetBundle       (CSP / X-Frame-Options: DENY / Referrer-Policy)
  4. SessionBundle      (加密 HttpOnly SameSite=Lax Cookie，密钥来自 SESSION_SECRET)
  5. CsrfBundle         (Double-Submit + Fetch Metadata，排除 GET/HEAD/OPTIONS)
  │
  ▼ [Request-Scoped Context Binding — 抹平 Native vs CF 差异]
  6. on_before_handle(Scope::Global):
     - 读取 ctx.require(@orm_plugin.db_key)（Native 来自 app.provide，CF 来自 env_mapper 绑定）
     - 注入 traceparent / route / actor_id 到 QueryContext，回写 ctx.set(@orm_plugin.db_key, req_db)
     - 从 @security.session_key 解析登录态，写入 actor_key（仅在受保护路由强制 require）
  7. on_error(Scope::Global):
     - @orm_plugin.data_error_mapper（将 DataError 统一映射为 RFC 9457 ProblemDetails）
  │
  ▼ [业务路由层]
  8. app.mount("/api/v1", api_app)
     - 公开组：/auth/register, /auth/login, /auth/logout, /invites/:token/preview
     - 鉴权组（guard_group require_auth）：/bootstrap, /me/*, /views/*, /projects/*,
       /columns/*, /tasks/*, /subtasks/*, /comments/*, /attachments/*, /search, /notifications/*
  9. 开发态挂载 /openapi.json 与 /docs（Scalar UI）
  │
  ▼ [Stage Fallback — 必须最后挂载！]
 10. SsrBundle(
       engine = QjsSsrEngine (Native) | DevProxyEngine (Dev) | JsNativeModuleEngine (CF),
       assets = embedded_public_assets() (Native) | Cloudflare Static Assets (CF),
       options = SsrOptions(
         api_prefixes = ["/api", "/healthz", "/readyz"],
         route_rules = [
           SsrRouteRule::prerender("/"),          // 可选公开介绍页
           SsrRouteRule::dynamic("/login"),
           SsrRouteRule::dynamic("/register"),
           SsrRouteRule::dynamic("/invite/*"),
           SsrRouteRule::dynamic("/app/*"),       // 登录态严格 Dynamic，杜绝缓存串号
         ]
       )
     )
```

---

## 4. 双引擎数据层架构（Native SQLite WAL ↔ Cloudflare D1）

### 4.1 依赖注入对比

| 运行环境 | `Db` 初始化方式 | 绑定入口 | 后台维护 |
| :--- | :--- | :--- | :--- |
| **Native + SQLite** | 启动时单例 `SqliteDriver::open(SqliteConfig(path, wal_mode=true, foreign_keys=true, busy_timeout_ms=5000, reader_pool_size=4))` | `@orm_plugin.bundle(db, on_close=...)` 注册 `provide(db_key)` + `HealthCheck` + `Lifecycle` | `Lifecycle::run_background`（连接池清理 + 30 天回收站物理删除 + 即将逾期提醒扫描 + 过期租约清理） |
| **Cloudflare + D1** | **每请求构造**：在 `to_fetch_handler(app, env_mapper=...)` 从 `JsEnv` 取 `env.DB`，构造 `Db::Db(D1Driver::D1Driver(d1), hooks=...)` | `EnvBuilder::bind(@orm_plugin.db_key, req_db)`；经 `Context::require` 与 SSR `loopback_fetch` 自动透传 | `@ciallo_js.to_scheduled_handler`（Cloudflare Cron Triggers 驱动同一 `MaintenanceService`） |

### 4.2 D1-Safe 关键实现约定

1. **ID 生成**：全表采用 `unmbt/ciallo-id` 的 `UlidGenerator` 生成 26 字符有序 `TEXT` 主键（如 `01JEX...`）。
2. **事务边界**：
   - 多表写入（如创建项目+默认列、创建任务+负责人+标签+动态、非空列迁移+删列、成员交接+移出）：使用 `db.transaction(tx => ...)`，内部**仅含纯写语句**（`tx.insert`/`tx.update`/`tx.delete`），所有前置校验与查询在进入写之前完成。
   - 依赖 `rows_affected` 的单行原子 CAS（如抢占编辑锁 `UPDATE edit_locks ... WHERE ...`、乐观锁单行更新 `UPDATE tasks SET ..., version = version + 1 WHERE id = ? AND version = ?`）：**直接调用单条 `db.update(...)` / `raw_exec(db, ...)`**（避免被 `D1Tx` 批缓冲返回占位 `0L`）。
3. **批量分片**：`packages/repo/batch.mbt` 统一提供 `chunk_ids(ids, max_chunk=80)` 辅助函数，确保任何 `IN (...)` 或批量更新永不触碰 D1 的 100 绑定参数上限。
4. **Fractional Indexing 排序**：`packages/domain/lexorank.mbt` 实现基数 62（`0-9A-Za-z`）中点字符串计算（`rank_between(prev?, next?)`），相邻间距耗尽时仅对单列做一次低频重平衡。

---

## 5. 完整数据库 Schema（SQLite / D1 统一 DDL）

以下 DDL 同时兼容 Native SQLite 3.45+ 与 Cloudflare D1（外键全部开启 `PRAGMA foreign_keys = ON`，时间戳统一 `INTEGER` 存 Unix ms）：

### 5.1 `migrations/0001_init_core.sql`（账号、项目、分栏、任务、子任务、标签）

```sql
-- 1. 用户表
CREATE TABLE users (
  id TEXT PRIMARY KEY,
  email TEXT NOT NULL UNIQUE,
  password_hash TEXT NOT NULL,
  display_name TEXT NOT NULL,
  avatar_color TEXT NOT NULL DEFAULT '#3B82F6',
  avatar_blob_key TEXT,
  timezone TEXT NOT NULL DEFAULT 'Asia/Shanghai',
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);

-- 2. 项目 / 空间表（统一承载 inbox / private / shared）
CREATE TABLE projects (
  id TEXT PRIMARY KEY,
  kind TEXT NOT NULL CHECK (kind IN ('inbox', 'private', 'shared')),
  name TEXT NOT NULL,
  color TEXT NOT NULL DEFAULT '#6366F1',
  announcement TEXT NOT NULL DEFAULT '',
  default_view TEXT NOT NULL DEFAULT 'board' CHECK (default_view IN ('list', 'board')),
  viewer_can_comment INTEGER NOT NULL DEFAULT 1,
  owner_id TEXT NOT NULL REFERENCES users(id),
  archived_at INTEGER,
  deleted_at INTEGER,
  deleted_by TEXT REFERENCES users(id),
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX idx_projects_owner_kind ON projects(owner_id, kind) WHERE deleted_at IS NULL;
CREATE INDEX idx_projects_deleted ON projects(deleted_at) WHERE deleted_at IS NOT NULL;

-- 3. 项目成员与用户侧边栏偏好（星标/置顶/拖拽排序）
CREATE TABLE project_members (
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role TEXT NOT NULL CHECK (role IN ('owner', 'admin', 'member', 'viewer')),
  is_starred INTEGER NOT NULL DEFAULT 0,
  is_pinned INTEGER NOT NULL DEFAULT 0,
  sidebar_position TEXT NOT NULL DEFAULT 'n',
  joined_at INTEGER NOT NULL,
  PRIMARY KEY (project_id, user_id)
);
CREATE INDEX idx_project_members_user ON project_members(user_id, is_pinned DESC, sidebar_position ASC);

-- 4. 看板工作流分栏
CREATE TABLE columns (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  color TEXT NOT NULL DEFAULT '#94A3B8',
  position TEXT NOT NULL,
  wip_limit INTEGER,
  is_done_column INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX idx_columns_project_pos ON columns(project_id, position ASC);

-- 5. 任务主表
CREATE TABLE tasks (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  column_id TEXT NOT NULL REFERENCES columns(id),
  prev_column_id TEXT,                -- 勾选完成前的原列，取消勾选时退回
  title TEXT NOT NULL,
  description_md TEXT NOT NULL DEFAULT '',
  priority INTEGER NOT NULL DEFAULT 3 CHECK (priority BETWEEN 1 AND 4), -- 1紧急 2高 3中 4低
  due_at INTEGER,                     -- 截止时间戳 (Unix ms)
  remind_at INTEGER,                  -- 提前提醒时间戳 (Unix ms)
  remind_sent_at INTEGER,             -- 防重复发送提醒标记
  planned_today_date TEXT,            -- 'YYYY-MM-DD'，手动加入今日计划且不篡改 due_at
  completed_at INTEGER,               -- 非空表示已完成；看板默认仅平铺近 7 天
  position TEXT NOT NULL,
  creator_id TEXT NOT NULL REFERENCES users(id),
  version INTEGER NOT NULL DEFAULT 1, -- 乐观锁版本号
  archived_at INTEGER,
  deleted_at INTEGER,                 -- 30 天回收站软删除时间
  deleted_by TEXT REFERENCES users(id),
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX idx_tasks_board ON tasks(project_id, column_id, position ASC)
  WHERE deleted_at IS NULL AND archived_at IS NULL;
CREATE INDEX idx_tasks_due ON tasks(due_at)
  WHERE deleted_at IS NULL AND archived_at IS NULL AND completed_at IS NULL;
CREATE INDEX idx_tasks_planned_today ON tasks(planned_today_date)
  WHERE deleted_at IS NULL AND archived_at IS NULL AND completed_at IS NULL AND planned_today_date IS NOT NULL;
CREATE INDEX idx_tasks_creator ON tasks(creator_id, created_at DESC) WHERE deleted_at IS NULL;
CREATE INDEX idx_tasks_trash ON tasks(project_id, deleted_at DESC) WHERE deleted_at IS NOT NULL;

-- 6. 任务负责人（单人主责 + 多人协同）
CREATE TABLE task_assignees (
  task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  is_primary INTEGER NOT NULL DEFAULT 0,
  assigned_at INTEGER NOT NULL,
  PRIMARY KEY (task_id, user_id)
);
CREATE INDEX idx_task_assignees_user ON task_assignees(user_id, task_id);

-- 7. 子任务检查项
CREATE TABLE subtasks (
  id TEXT PRIMARY KEY,
  task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  is_done INTEGER NOT NULL DEFAULT 0,
  position TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX idx_subtasks_task_pos ON subtasks(task_id, position ASC);

-- 8. 项目彩色标签库 & 关联表
CREATE TABLE tags (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  color TEXT NOT NULL DEFAULT '#10B981',
  created_at INTEGER NOT NULL,
  UNIQUE (project_id, name)
);

CREATE TABLE task_tags (
  task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
  tag_id TEXT NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
  PRIMARY KEY (task_id, tag_id)
);
CREATE INDEX idx_task_tags_tag ON task_tags(tag_id, task_id);
```

### 5.2 `migrations/0002_init_collab_and_fts.sql`（附件、评论、动态留痕、邀请、通知、FTS5）

```sql
-- 9. 附件元数据（二进制内容经 BlobStore 存于本地磁盘或 R2）
CREATE TABLE attachments (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
  comment_id TEXT,
  uploader_id TEXT NOT NULL REFERENCES users(id),
  file_name TEXT NOT NULL,
  content_type TEXT NOT NULL,
  size_bytes INTEGER NOT NULL,
  storage_key TEXT NOT NULL UNIQUE,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_attachments_task ON attachments(task_id, created_at ASC);

-- 10. 评论表
CREATE TABLE comments (
  id TEXT PRIMARY KEY,
  task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
  author_id TEXT NOT NULL REFERENCES users(id),
  body_md TEXT NOT NULL,
  mentions_json TEXT NOT NULL DEFAULT '[]', -- 被 @提及的 user_id JSON 数组
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX idx_comments_task ON comments(task_id, created_at ASC);

-- 11. 不可篡改状态流转与操作动态
CREATE TABLE activity_logs (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  task_id TEXT REFERENCES tasks(id) ON DELETE CASCADE,
  actor_id TEXT NOT NULL REFERENCES users(id),
  action TEXT NOT NULL,               -- task.created / task.moved / task.completed / task.reopened / task.transferred ...
  payload_json TEXT NOT NULL DEFAULT '{}',
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_activity_task ON activity_logs(task_id, created_at ASC);
CREATE INDEX idx_activity_project ON activity_logs(project_id, created_at DESC);

-- 12. 成员邀请与审批（支持邮箱定向邀请 & 分享链接）
CREATE TABLE project_invites (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  inviter_id TEXT NOT NULL REFERENCES users(id),
  kind TEXT NOT NULL CHECK (kind IN ('email', 'link')),
  target_email TEXT,
  token TEXT NOT NULL UNIQUE,
  preset_role TEXT NOT NULL CHECK (preset_role IN ('admin', 'member', 'viewer')),
  requires_approval INTEGER NOT NULL DEFAULT 0,
  expires_at INTEGER NOT NULL,
  revoked_at INTEGER,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_invites_project ON project_invites(project_id) WHERE revoked_at IS NULL;

CREATE TABLE project_join_requests (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  invite_id TEXT NOT NULL REFERENCES project_invites(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  status TEXT NOT NULL CHECK (status IN ('pending', 'approved', 'rejected')),
  reviewed_by TEXT REFERENCES users(id),
  created_at INTEGER NOT NULL,
  reviewed_at INTEGER,
  UNIQUE (project_id, user_id, status)
);

-- 13. 低噪音通知收件箱（仅 4 类克制事件）
CREATE TABLE notifications (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  project_id TEXT REFERENCES projects(id) ON DELETE CASCADE,
  task_id TEXT REFERENCES tasks(id) ON DELETE CASCADE,
  actor_id TEXT REFERENCES users(id),
  kind TEXT NOT NULL CHECK (kind IN ('assigned', 'mentioned', 'due_soon', 'reopened')),
  title TEXT NOT NULL,
  body TEXT NOT NULL DEFAULT '',
  read_at INTEGER,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_notifications_user_unread ON notifications(user_id, read_at, created_at DESC);

-- 14. 全局瞬时搜索 FTS5 索引（由 Service 层在写事务内同步维护，不依赖触发器）
CREATE VIRTUAL TABLE task_search_fts USING fts5(
  task_id UNINDEXED,
  project_id UNINDEXED,
  title,
  description_text,
  subtasks_text,
  comments_text,
  tokenize = 'unicode61'
);
```

### 5.3 `migrations/0003_init_leases.sql`（MVP 在场感知与描述编辑锁租约表）

```sql
-- 15. 项目在场心跳租约（TTL 30s，前端活跃页每 12s 心跳续租）
CREATE TABLE presence_leases (
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  active_task_id TEXT,
  expires_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (project_id, user_id)
);
CREATE INDEX idx_presence_project_exp ON presence_leases(project_id, expires_at);

-- 16. 任务描述字段编辑锁（TTL 45s，前端聚焦编辑框抢占、每 15s 续租、失焦立即释放）
CREATE TABLE edit_locks (
  task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
  field_name TEXT NOT NULL DEFAULT 'description',
  holder_user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  lease_token TEXT NOT NULL,
  expires_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (task_id, field_name)
);
CREATE INDEX idx_edit_locks_exp ON edit_locks(expires_at);
```

---

## 6. 跨端端口抽象（`packages/ports`）

### 6.1 `BlobStore`（附件存储）
```moonbit
pub(open) trait BlobStore {
  async fn put(Self, key~ : String, content_type~ : String, data~ : Bytes) -> Unit raise BlobError
  async fn get(Self, key~ : String) -> BlobObject? raise BlobError
  async fn delete(Self, key~ : String) -> Unit raise BlobError
}
```
* **Native**：`FsBlobStore` 写入 `FLOWBOARD_BLOB_DIR`（防路径穿越校验，仅允许 ULID/安全 key）。
* **Cloudflare**：`R2BlobStore` 通过 `env_mapper` 每请求绑定 `env.BLOBS`（Cloudflare R2Bucket FFI）。
* **安全限制**：单附件最大 10 MB，仅允许白名单 MIME（`image/png`、`image/jpeg`、`image/webp`、`image/gif`、`application/pdf`、`text/plain` 等），下载路由强制校验当前用户对 `attachment.project_id` 的读权限，并附加 `Content-Disposition` 与 `X-Content-Type-Options: nosniff`。

### 6.2 `RealtimeHub`（MVP 租约轮询 → 二期 WS/DO 无痛升级）
```moonbit
pub(open) trait RealtimeHub {
  async fn heartbeat(Self, project_id~ : String, user_id~ : String, active_task_id~ : String?, now_ms~ : Int64) -> Array[PresenceMember] raise
  async fn acquire_edit_lock(Self, task_id~ : String, field_name~ : String, user_id~ : String, lease_token~ : String, now_ms~ : Int64) -> EditLockOutcome raise
  async fn renew_edit_lock(Self, task_id~ : String, field_name~ : String, user_id~ : String, lease_token~ : String, now_ms~ : Int64) -> Bool raise
  async fn release_edit_lock(Self, task_id~ : String, field_name~ : String, user_id~ : String, lease_token~ : String) -> Unit raise
  async fn get_edit_lock(Self, task_id~ : String, field_name~ : String, now_ms~ : Int64) -> EditLockInfo? raise
}
```
* **MVP 默认实现**：`SqlLeaseRealtimeHub` 直接基于 `Db` 操作 `presence_leases` 与 `edit_locks`，**Native SQLite 与 CF D1 100% 共享同一实现**。
* **抢锁原子性（CAS）**：`acquire_edit_lock` 使用单条原子 SQL（非 `D1Tx`）完成：
  ```sql
  INSERT INTO edit_locks (task_id, field_name, holder_user_id, lease_token, expires_at, updated_at)
  VALUES (?, ?, ?, ?, ?, ?)
  ON CONFLICT (task_id, field_name) DO UPDATE SET
    holder_user_id = excluded.holder_user_id,
    lease_token    = excluded.lease_token,
    expires_at     = excluded.expires_at,
    updated_at     = excluded.updated_at
  WHERE edit_locks.expires_at < excluded.updated_at
     OR edit_locks.holder_user_id = excluded.holder_user_id;
  ```
  执行后再读一次当前 `edit_locks` 记录：若 `lease_token` 匹配则抢锁成功，否则返回占用者姓名与到期时间（前端据此展示「XXX 正在编辑此描述…」并锁定文本框）。
* **二期演进**：只需在 Native 注入基于 `App::ws` 的 `WsRealtimeHub`、在 CF 注入基于 Durable Objects 的 `DoRealtimeHub`，业务层零改动。

### 6.3 密码哈希跨端兼容
* 统一使用 `@security.Pbkdf2Hasher`（HMAC-SHA256，遵循 OWASP 参数并兼顾 Cloudflare Workers CPU 时间预算），哈希串自带算法/迭代/盐值前缀，未来升级 `Argon2idHasher` 时可按前缀平滑双轨验证并登录重哈希。

---

## 7. Track B 双端 SSR 架构（React 19 + Vinext）

### 7.1 三种运行形态完全复用同一套前端代码

| 阶段/目标 | SSR 引擎 | 静态资源 | 内部 API 通信 |
| :--- | :--- | :--- | :--- |
| **本地开发** | `DevProxyEngine`（代理至 Vite/Vinext Dev Server + HMR WS） | Vite 实时服务 | 浏览器直接访问 Native Server，开发期自动热更新 |
| **Native 生产** | `QjsSsrEngine::from_embedded`（`ciallo-qjs-pack` 将 `dist/server` 编成 QuickJS 字节码） | `ciallo-qjs-pack --assets-only` 编入 `assets.gen.mbt`（含 `.br`/`.gz` 预压缩） | `http://ciallo.internal/api/v1/*` 零网络内存环回 |
| **Cloudflare 生产** | `JsNativeModuleEngine::from_esm_handler`（直接 import `dist/server/index.js`，零 QuickJS） | Cloudflare Workers `[assets]` 或 CDN 托管 `dist/client` | `http://ciallo.internal/api/v1/*` 零网络内存环回 |

### 7.2 契约与 SDK 闭环
```text
packages/contract/*.mbt (#ciallo.schema)
  ──▶ ciallo-gen schema ──▶ packages/contract/*.schema.gen.mbt
  ──▶ packages/app 路由注册 (*_typed)
  ──▶ 导出 openapi.json（快照防漂移）
  ──▶ ciallo-gen eden --target ts ──▶ frontend/lib/api.client.ts
```

### 7.3 前端状态与乐观更新分层
* **服务端首屏（RSC / SSR）**：`/app/today`、`/app/inbox`、`/app/projects/:id` 并发内调 `/api/v1/bootstrap`（用户信息、侧边栏空间与计数、未读通知数）与当前视图数据，直出完整首屏 HTML。
* **客户端工作台 Store**：水合接管后维护乐观更新队列（拖拽换列、勾选完成 0.8s 动效后移列、行内快创），失败时按 RFC 9457 错误码自动回滚并提示（如 `409` 非空列/交接/乐观锁冲突、`423` 编辑锁占用）。
* **轻量同步轮询**：当用户位于某个共享项目视图且浏览器标签页可见（`document.visibilityState === "visible"`）时，每 10~12 秒执行一次合并请求 `POST /api/v1/projects/:id/sync`（上报在场心跳 + 传 `since_updated_at` 增量拉取变更卡片与在场成员列表），后台静默合并到看板，零整页闪烁。
