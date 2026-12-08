# FlowBoard 需求规格与验收矩阵（`REQ-FB-*`）

- **状态**：Implemented（MVP Phase 0–7 全量交付并双端验收通过）
- **需求来源**：[`docs/prd.md`](../prd.md) ＋ 双端运行时架构约束（Native + SQLite / Cloudflare Workers + D1）
- **追踪规则**：每条 `REQ-FB-*` 均需在实现阶段绑定对应的测试文件或双端门禁证据，验收通过后将状态更新为 `Implemented`。

---

## 1. 需求域编号总览

| 前缀 | 业务/技术域 | 覆盖范围 |
| :--- | :--- | :--- |
| `REQ-FB-INFRA-*` | 双端底座与工程闭环 | `moon.work` 本地联调、SQLite/D1 双库、D1 守卫、迁移、Track B SSR、安全与可观测性 |
| `REQ-FB-AUTH-*` | 账号认证与冷启动 | 注册/登录/登出、加密 Session、CSRF、个人收集箱与 4 条冷启动引导卡片 |
| `REQ-FB-FOCUS-*` | 个人效能中心 | 收集箱（Inbox）、今日聚焦（Today + 加入今日计划）、即将到来（Upcoming）、我创建的、私人清单 |
| `REQ-FB-PROJ-*` | 共享项目与双视图引擎 | 清单↔看板同源双模、自定义列（增删改/调序/色标）、列 WIP 上限提醒、开箱模板库、置顶与侧边栏排序 |
| `REQ-FB-TASK-*` | 任务卡片体系 | 1 秒连续回车创建、行内快捷语法识别（日期/`@`/`#`/`!1-4`）、基础属性、子任务进度、富文本与附件、评论与动态留痕 |
| `REQ-FB-FLOW-*` | 拖拽流转、快捷效率与消噪 | 同列/跨列拖拽、完成框↔已完成列双向联动、跨空间隐私确认、悬停单键快捷、多选批量操作、5 秒后悔药、7 天自动折叠 |
| `REQ-FB-COLLAB-*` | 多用户协作与防呆保护 | 4 级 RBAC 权限矩阵、邮箱/链接邀请与审批、克制型通知收件箱、全局瞬时搜索、在场绿环与描述编辑锁（租约+轮询）、非空列迁移保护、成员离场任务交接、30 天回收站 |
| `REQ-FB-UI-*` | 三栏一屏工作台与降噪规范 | 左侧可折叠导航、中央主画布、右侧非阻塞详情抽屉、卡片最多四要素空值隐藏、全局极速新建浮层、响应式自适应 |

---

## 2. 需求规格与验收矩阵

### 2.1 双端底座与工程闭环（`REQ-FB-INFRA-*`）

| ID | 需求摘要 | 验收标准（可验证行为） | 优先级 | 状态 | 验证证据 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `REQ-FB-INFRA-01` | 一核双壳与本地 `ciallo` 联调 | `packages/*` 声明 `supported_targets = "-all+native+js"` 且零 `#cfg`；`moon.work` 直接挂载 `../ciallo/packages/*`，双目标 `moon check --deny-warn` 通过 | P0 | Implemented | `moon check --target native/js --deny-warn` (0 warn) |
| `REQ-FB-INFRA-02` | Native + SQLite WAL 完整运行 | `cmd/server-native` 内嵌 SQLite WAL（1 写多读）与 QuickJS 字节码/静态资源，支持单二进制启动、自动执行 `migrations/*.sql` 与优雅停机 | P0 | Implemented | `build-native.mjs --check` & `scripts/run-e2e.mjs` (Native+SQLite) |
| `REQ-FB-INFRA-03` | Cloudflare Workers + D1 + R2 运行 | `cmd/worker-cf` 经 `to_fetch_handler` + `env_mapper` 每请求绑定 `D1Driver` 与 R2 `BlobStore`，通过 `JsNativeModuleEngine` 零 QuickJS 运行同一份 WinterTC SSR 产物，`wrangler dev` 冒烟通过 | P0 | Implemented | `build-cf.mjs` & `scripts/run-e2e.mjs` (Cloudflare+D1+R2 + Cron) |
| `REQ-FB-INFRA-04` | D1-Safe 事务与参数纪律守卫 | 测试层内置模拟 D1 约束代理（禁事务内 `RETURNING`、禁写后读、限单句 ≤ 100 参数），全部业务集成测试在该代理下 100% 通过 | P0 | Implemented | `packages/repo/d1_guard_test.mbt` & `packages/app/phase*_test.mbt` (`11/11` native) |
| `REQ-FB-INFRA-05` | 契约单一事实源与防漂移 | `#ciallo.schema` 生成 `*.schema.gen.mbt`，导出 `openapi.json` 并通过 `ciallo-gen eden --target ts` 生成 `frontend/lib/api.client.ts`，带 `--check` 防漂移门禁 | P0 | Implemented | `bun scripts/gen-contracts.mjs --check` |
| `REQ-FB-INFRA-06` | 安全基线与 RFC 9457 错误收口 | 全站启用 `SessionBundle`（HttpOnly/SameSite=Lax）、`CsrfBundle`、`HelmetBundle`、`CompressBundle` 与 `@orm_plugin.data_error_mapper`；`/api/*` 未命中或异常严格返回 `application/problem+json` 且不被 SSR 吞掉 | P0 | Implemented | `packages/app/app.mbt` & `phase1_test.mbt` |
| `REQ-FB-INFRA-07` | Track B 双端 SSR 与零网络内调 | 访问 `/app/*` 在 SSR 阶段通过 `http://ciallo.internal/api/v1/*` 并发拉取数据并透传 Cookie，首屏 HTML 含真实数据且无 Hydration Mismatch；登录态页面配置 `SsrRouteRule::dynamic` 杜绝跨用户缓存串号 | P0 | Implemented | `scripts/run-e2e.mjs` (`/` + `/login` + `/app/today` + `/app/projects/:id` HTML) |

---

### 2.2 账号认证与冷启动（`REQ-FB-AUTH-*`）

| ID | 需求摘要 | 验收标准（可验证行为） | 优先级 | 状态 | 验证证据 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `REQ-FB-AUTH-01` | 邮箱密码注册、登录与登出 | 支持注册（邮箱唯一校验、密码哈希存储）、登录（签发加密 Session Cookie + `regenerate` 防会话固定）、登出（销毁 Session）；跨 Native/CF 均可验证同一密码哈希 | P0 | Implemented | `packages/app/phase1_test.mbt` & `scripts/run-e2e.mjs` |
| `REQ-FB-AUTH-02` | 用户资料与头像/配色标识 | 支持查看/修改昵称、头像颜色或图片头像、默认时区；未登录访问受保护 API 返回 `401`，访问 `/app/*` 服务端 SSR 重定向至 `/login?next=...` | P0 | Implemented | `phase1_test.mbt` & `run-e2e.mjs` (`/app/today` 307 redirect) |
| `REQ-FB-AUTH-03` | 新用户冷启动引导初始化 | 首次注册原子初始化：1 个系统默认 `Inbox`（不可删）＋ 1 个带 4 条可真实交互引导卡片的示例共享项目（涵盖勾选完成、悬停 `D` 设日期、拖拽分栏、右上角邀请体验） | P1 | Implemented | `packages/service/auth_service.mbt` & `phase1_test.mbt` |

---

### 2.3 个人效能中心（`REQ-FB-FOCUS-*`）

| ID | 需求摘要 | 验收标准（可验证行为） | 优先级 | 状态 | 验证证据 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `REQ-FB-FOCUS-01` | 收集箱（Inbox） | 临时灵感统一暂存，导航栏实时展示未完成待整理数量；支持将收集箱任务拖拽或操作移入任意私人清单或共享项目 | P0 | Implemented | `phase1_test.mbt`, `frontend/app/app/inbox/page.tsx`, `run-e2e.mjs` |
| `REQ-FB-FOCUS-02` | 今日聚焦（Today）跨项目聚合 | 自动聚合用户可见所有项目（私人＋共享）中「已逾期或今日截止」且由我负责（或无负责人的个人任务）的未完成任务；同时聚合「手动加入今日计划（`planned_today_date = today`）」的任务且**不篡改其原 `due_at`** | P0 | Implemented | `phase1_test.mbt`, `phase3_test.mbt`, `frontend/app/app/today/page.tsx` |
| `REQ-FB-FOCUS-03` | 即将到来（Upcoming）与我创建的 | 「即将到来」按日期分组展示未来 7 天及更远期已排期任务；「我创建的」汇总所有 `creator_id = me` 的活跃任务并支持按项目/状态筛选 | P1 | Implemented | `phase1_test.mbt`, `frontend/app/app/{upcoming,created}/page.tsx` |
| `REQ-FB-FOCUS-04` | 私人清单（Private Lists） | 用户可增删改私人清单，默认严格私有（仅本人可见、无成员列表）；任何其他用户直接请求其 ID 返回 `403`/`404` 零信息泄露 | P0 | Implemented | `phase1_test.mbt`, `frontend/app/app/lists/[id]/page.tsx` |

---

### 2.4 共享项目与双视图引擎（`REQ-FB-PROJ-*`）

| ID | 需求摘要 | 验收标准（可验证行为） | 优先级 | 状态 | 验证证据 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `REQ-FB-PROJ-01` | 共享项目 CRUD、公告、星标与排序 | 支持创建/编辑共享项目（名称、色标、一句话公告、默认视图、星标收藏）；支持用户在左侧导航拖拽排序及置顶常用项目（用户维度偏好持久化） | P0 | Implemented | `phase2_test.mbt`, `WorkspaceShell.tsx`, `BoardWorkspace.tsx` |
| `REQ-FB-PROJ-02` | 清单 ↔ 看板同源双模视图 | 同一项目一键切换「清单视图」（纵向紧凑、支持按状态/负责人/优先级折叠分组）与「看板视图」（横向分栏），共享同一数据源与过滤条件（`仅看我的`/`仅看逾期`/`多维筛选`/`排序`/`隐藏已完成`） | P0 | Implemented | `phase2_test.mbt`, `BoardWorkspace.tsx` |
| `REQ-FB-PROJ-03` | 自定义工作流分栏与 WIP 容量提醒 | 新建项目默认含 `待处理`/`进行中`/`待验收`/`已完成`（其中 `已完成` 标 `is_done_column = true`）；支持增删列、重命名、调序、设置列颜色与 `wip_limit`；列内活跃任务数 > `wip_limit` 时列头温和变色预警（不阻断操作） | P0 | Implemented | `phase2_test.mbt`, `phase4_test.mbt`, `BoardWorkspace.tsx` |
| `REQ-FB-PROJ-04` | 项目开箱模板库 | 内置 4 套开箱模板（通用敏捷研发、市场活动筹备、内容排期、空白项目），创建项目选择模板时在单事务内批量初始化预设分栏、标签与示例任务骨架 | P1 | Implemented | `phase2_test.mbt` (all 4 templates verified) |

---

### 2.5 任务卡片体系（`REQ-FB-TASK-*`）

| ID | 需求摘要 | 验收标准（可验证行为） | 优先级 | 状态 | 验证证据 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `REQ-FB-TASK-01` | 1 秒极速录入与连续回车 | 仅凭标题即可回车创建任务（零必填弹窗）；回车后立即保持输入框聚焦生成下一行空输入，`Esc` 或失焦收起；支持任意页面呼出全局极速新建浮层（含快捷键） | P0 | Implemented | `InlineTaskCreator.tsx`, `WorkspaceShell.tsx`, `phase3_test.mbt` |
| `REQ-FB-TASK-02` | 行内自然语言与快捷符号识别 | 输入标题时实时解析并高亮：中文/相对日期（如 `明天下午4点`、`周五`、`12月25日`）、`@成员` 选人、`#标签` 选/建标签、`!1`~`!4` 映射四档优先级；自动从最终标题剥离已识别令牌，按一次退格可撤销该次识别还原纯文本 | P1 | Implemented | `frontend/lib/quick-parse.test.ts` (`3/3` pass) & `InlineTaskCreator.tsx` |
| `REQ-FB-TASK-03` | 任务完整属性与彩色标签 | 支持标题、状态/分栏、单人主责或多人协同负责人、截止时间与提醒时间、四级优先级（1 紧急/2 高/3 中/4 低）、项目内彩色标签库 | P0 | Implemented | `phase2_test.mbt`, `phase3_test.mbt`, `TaskDetailDrawer.tsx` |
| `REQ-FB-TASK-04` | 子任务检查项与进度透出 | 任务详情内支持子任务增删改、勾选、拖拽排序；列表/看板外部缩略卡片自动汇总并展示 `completed/total`（如 `3/5`）进度 | P0 | Implemented | `phase3_test.mbt`, `TaskCard.tsx`, `TaskDetailDrawer.tsx` |
| `REQ-FB-TASK-05` | 富文本正文与图片/文件附件 | 详情抽屉支持 Markdown/富文本编辑，支持粘贴/拖拽上传图片与文件附件（经 `BlobStore` 存本地磁盘或 R2，受项目读权限鉴权下载，限制单文件大小与 MIME 白名单） | P1 | Implemented | `phase5_test.mbt` & `run-e2e.mjs` (FsBlobStore + R2) |
| `REQ-FB-TASK-06` | 评论区与不可篡改动态留痕 | 评论支持正文、`@项目成员` 与附图，支持按「全部评论」与「含状态变更的完整动态」切换视图；所有关键字段变更（状态、负责人、截止日、移入移出项目等）自动追加不可篡改 `activity_logs` | P0 | Implemented | `phase3_test.mbt`, `TaskDetailDrawer.tsx` |

---

### 2.6 拖拽流转、快捷效率与完成消噪（`REQ-FB-FLOW-*`）

| ID | 需求摘要 | 验收标准（可验证行为） | 优先级 | 状态 | 验证证据 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `REQ-FB-FLOW-01` | 同列/跨列卡片拖拽与列拖拽 | 支持看板内卡片上下调序、跨列流转及列标题栏横向调序，后端基于 Fractional Index 单行更新 `position` 并带乐观锁校验 | P0 | Implemented | `domain_test.mbt`, `phase3_test.mbt`, `BoardWorkspace.tsx` |
| `REQ-FB-FLOW-02` | 状态列与完成勾选框双向联动 | ① 拖入 `is_done_column` 列 → 自动标记完成（记录 `completed_at` 与 `prev_column_id`）；② 点击任意列完成框 → 卡片停顿 0.8s 动效后自动归入 `已完成` 列顶部；③ 再次取消勾选 → 自动退回 `prev_column_id`（若原列已删则回退至首个非完成列） | P0 | Implemented | `phase3_test.mbt`, `run-e2e.mjs`, `BoardWorkspace.tsx` |
| `REQ-FB-FLOW-03` | 跨空间拖拽与隐私防呆确认 | 支持将中央画布卡片拖向左侧导航的任意私人清单或共享项目；当来源为 `inbox`/`private` 且目标为 `shared` 时，前端必须弹出轻确认提示，且 API 校验目标项目写权限 | P0 | Implemented | `phase3_test.mbt`, `WorkspaceShell.tsx` |
| `REQ-FB-FLOW-04` | 鼠标悬停单键快捷控制 | 指针悬停卡片上方（且无输入框聚焦）时，支持 `Space`（开关详情抽屉）、`M`（认领/取消指派给自己）、`D`（卡片旁弹迷你日期选择器）、`P`（呼出优先级菜单）、`E`（原位重命名标题） | P1 | Implemented | `frontend/components/TaskCard.tsx`, `BoardWorkspace.tsx` |
| `REQ-FB-FLOW-05` | 多选连选与批量操作悬浮条 | 支持 `Shift` 首尾连选与卡片多选框，底部升起批量操作条；后端分片原子执行批量指派、统一顺延截止日（如 `+1天`）、批量移列、批量贴标、批量归档（遵循 D1 参数分片规则） | P1 | Implemented | `phase6_test.mbt` (95 tasks under D1Guard), `run-e2e.mjs`, `BoardWorkspace.tsx` |
| `REQ-FB-FLOW-06` | 5 秒后悔药（秒级撤销） | 勾选完成、归档、删除任务后，左下角出现 5 秒轻提示条带「撤销」按钮，点击调用逆向恢复 API 原位恢复状态/分栏/顺序 | P0 | Implemented | `phase3_test.mbt`, `run-e2e.mjs`, `BoardWorkspace.tsx` |
| `REQ-FB-FLOW-07` | 已完成列 7 天自动折叠 | 看板 `已完成` 列默认仅平铺展示 `completed_at >= now - 7d` 的卡片；超过 7 天自动折叠至底部「查看更早归档任务」分页入口，且始终可被全局搜索检出 | P0 | Implemented | `phase3_test.mbt` (8d clock jump), `BoardWorkspace.tsx` |

---

### 2.7 多用户协作、权限矩阵与防呆保护（`REQ-FB-COLLAB-*`）

| ID | 需求摘要 | 验收标准（可验证行为） | 优先级 | 状态 | 验证证据 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `REQ-FB-COLLAB-01` | 共享项目四级 RBAC 权限矩阵 | 服务端严格强校验 `Owner` / `Admin` / `Member` / `Viewer` 全部 7 项操作边界（见 PRD 第五章矩阵：含 `Member` 仅可删自己创建的任务、`Viewer` 评论受项目开关控制、`Admin` 不可改动 `Owner`、仅 `Owner` 可移交/归档/删除项目），越权一律返回 `403` | P0 | Implemented | `domain_test.mbt` & `phase4_test.mbt` |
| `REQ-FB-COLLAB-02` | 成员邀请、分享链接与审批流 | 支持邮箱定向邀请与生成带有效期/角色预设/可选「需管理员审批」的分享链接，支持一键重置/失效链接及管理员审批入组 | P0 | Implemented | `phase4_test.mbt`, `run-e2e.mjs`, `ProjectShareModal.tsx` |
| `REQ-FB-COLLAB-03` | 低噪音通知收件箱 | 仅在 4 类事件写入通知：① 被指派任务、② 评论中被 `@提及`、③ 负责任务即将逾期（定时任务扫描）、④ 任务被他人退回非完成列；导航栏显示未读角标，支持单条/全部已读 | P1 | Implemented | `phase4_test.mbt`, `WorkspaceShell.tsx` |
| `REQ-FB-COLLAB-04` | 全局瞬时搜索（FTS5） | 基于 SQLite/D1 FTS5 跨用户有权访问的所有空间检索任务标题、描述、子任务、评论，支持按项目/负责人过滤，结果零越权泄露 | P0 | Implemented | `phase5_test.mbt`, `run-e2e.mjs`, `WorkspaceShell.tsx` |
| `REQ-FB-COLLAB-05` | 在场感知与描述编辑锁（MVP 租约+轮询） | ① 项目成员轮询心跳写入 `presence_leases`（TTL 30s），项目头部展示在线成员头像绿环；② 成员聚焦正文描述框时抢占 `edit_locks`（TTL 45s，每 15s 续租，失焦保存立即释放），其余成员打开同一任务时看到「XXX 正在编辑此描述…」且只读锁定，解锁后自动拉取最新版本 | P0 | Implemented | `phase5_test.mbt`, `run-e2e.mjs`, `BoardWorkspace.tsx`, `TaskDetailDrawer.tsx` |
| `REQ-FB-COLLAB-06` | 非空分栏删除保护 | 删除含任务（含未归档卡片）的看板列时，若未提供 `migrate_to_column_id`，后端拒绝并返回 `409`（携带受影响卡片数）；提供目标列后单事务迁移全部卡片并删除原列 | P0 | Implemented | `phase4_test.mbt`, `run-e2e.mjs`, `ColumnDeleteModal.tsx` |
| `REQ-FB-COLLAB-07` | 成员离场任务交接引导 | 移出成员或成员主动退出项目时，若其名下存在未完成负责任务且未传 `handover_mode`，后端拦截返回 `409`（携带任务数）；提供 `reassign(target_user_id)` 或 `unassign` 后单事务完成交接并移出成员 | P0 | Implemented | `phase4_test.mbt` (105 tasks chunked), `run-e2e.mjs`, `ProjectShareModal.tsx` |
| `REQ-FB-COLLAB-08` | 项目级 30 天回收站 | 被删除的任务与共享项目标记 `deleted_at` 进入 30 天回收站；支持管理员按删除人/时间检索并原位恢复；超过 30 天由后台任务（Native `Lifecycle` / CF Cron）物理清理 | P1 | Implemented | `phase4_test.mbt` (31d purge), `TrashModal.tsx`, `run-e2e.mjs` (CF scheduled) |

---

### 2.8 三栏一屏工作台与视觉降噪（`REQ-FB-UI-*`）

| ID | 需求摘要 | 验收标准（可验证行为） | 优先级 | 状态 | 验证证据 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `REQ-FB-UI-01` | 三栏弹性布局与非阻塞抽屉 | 左侧导航支持收起为纯图标模式；中央主画布支持横向滚动；点击任意卡片从右侧滑出 ~35% 宽详情抽屉且不遮死左侧看板，点击左侧其他卡片平滑切换抽屉内容 | P0 | Implemented | `WorkspaceShell.tsx`, `NonBlockingRightDrawer`, `TaskDetailDrawer.tsx` |
| `REQ-FB-UI-02` | 缩略卡片「空值隐藏、最多四要素」 | 看板缩略卡片严格遵循：无标签/无子任务/无描述/无评论/无日期时不渲染空白占位符；紧急/高优先级仅以左边缘细红/橙竖线表达；截止日期胶囊按未来灰/今日橙/逾期红自动着色 | P0 | Implemented | `frontend/components/TaskCard.tsx`, `tsc --noEmit` |
| `REQ-FB-UI-03` | 桌面优先 + 平板/移动端自适应 | 桌面端三栏完整展开；平板/移动端导航抽屉化、详情抽屉全屏滑入，核心列表/看板/快速新建可正常操作 | P2 | Implemented | Tailwind v4 responsive classes across `WorkspaceShell` & `BoardWorkspace` |

---

## 3. 明确延期至二期（Non-Goals for MVP）

以下事项当前状态为 `Deferred`，架构已为其预留端口但 MVP 不实现：
* WebSocket 实时推送与 Cloudflare Durable Objects（二期替换 `RealtimeHub` 适配器，业务层零改动）；
* 周期性重复任务规则（RRULE）与完整月历视图；
* 第三方 OAuth 登录（GitHub/Google）与邮件 SMTP 外发（MVP 站内邀请链接 + 本地调试可见邀请 URL）；
* 独立移动原生 App / 桌面客户端。
