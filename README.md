# FlowBoard（轻流协作看板）

基于 **MoonBit + `unmbt/ciallo`** 与 **React 19 + Vinext + Tailwind CSS v4 + shadcn/ui** 构建的全栈 SSR 多用户待办与共享看板应用，采用「一核三壳」架构，同一套零 `#cfg` 业务核心（`packages/*`）可运行在四种目标环境中：

1. **Native 单二进制 + SQLite WAL**（内嵌 QuickJS-NG SSR 字节码池与静态资源）
2. **Bun + 内置 `bun:sqlite`**（原生 JSC 执行 SSR + `Bun.serve`）
3. **Node.js 22.5+ + 内置 `node:sqlite`**（原生 V8 执行 SSR + `node:http`）
4. **Cloudflare Workers + D1 + R2 + Cron Triggers**（全球边缘分发 + V8 原生 SSR）

更多设计文档见 [`docs/README.md`](./docs/README.md)、[`docs/spec/architecture.md`](./docs/spec/architecture.md) 与 [`docs/spec/api-and-contracts.md`](./docs/spec/api-and-contracts.md)。

---

## 目录速览

```text
unmbt/flow-board/
├── moon.work                 # 工作区，直接挂载 "." 与 ../ciallo/packages/*
├── moon.mod                  # 模块定义（含 #ciallo.schema 构建规则）
├── wrangler.toml             # Cloudflare Workers / D1 / R2 / Assets / Cron 配置
├── migrations/               # SQLite & D1 统一 DDL 迁移脚本 (0001 ~ 0003)
├── packages/                 # 共享业务核心（supported_targets = "-all+native+js"，零 #cfg）
│   ├── domain/               # RBAC 矩阵、LexoRank 排序
│   ├── contract/             # #ciallo.schema DTO、校验器、openapi 辅助
│   ├── ports/                # AuthActor / BlobStore / RealtimeHub 端口 Trait
│   ├── repo/                 # D1-Safe 仓储、D1GuardDriver 守卫、FTS5 与租约表
│   ├── service/              # 注册冷启动、聚焦视图、看板流转、协作防呆、维护任务
│   └── app/                  # 路由、Session/CSRF、ProblemDetails 与 SsrBundle
├── cmd/
│   ├── server-native/        # Native + SQLite WAL + QuickJS-NG SSR 壳
│   ├── server-js/            # JS + SQLite (Bun bun:sqlite / Node node:sqlite) 壳
│   └── worker-cf/            # Cloudflare Workers + D1 + R2 + Cron 壳
├── frontend/                 # React 19 + Vinext (Vite 8) + Tailwind CSS v4 + shadcn/ui
└── scripts/                  # gen-contracts / build-native / build-js / build-cf / run-e2e
```

---

## 环境准备

在工作区根目录 `D:\project\moonbit`（或项目目录 `unmbt/flow-board`）下确保具备以下工具：

- **MoonBit 工具链**：`moon`
- **Bun**（推荐 ≥ `1.4`）和/或 **Node.js**（内置 `node:sqlite` 需 ≥ `22.5`，推荐 LTS/v24+）
- 本地同级仓库：`../ciallo`（已通过 `moon.work` 自动引用）

安装前端依赖（只需执行一次）：

```powershell
# 在 unmbt/flow-board/frontend 目录下
bun install
```

以下章节命令均默认当前目录为 **`unmbt/flow-board`**（从上级工作区执行时可加 `-C unmbt/flow-board` 或 `--cwd`）。

---

## 一、Native + SQLite WAL 启动（单二进制 + 内嵌 QuickJS-NG）

适合单机自托管、私有化部署，单个可执行文件内置全部前端页面、静态资源、QuickJS-NG SSR 引擎与 SQLite WAL 数据库（启动时自动建目录并幂等执行 `migrations/*.sql`）。

### 1. 构建发布产物

```powershell
bun scripts/build-native.mjs --check
```

该脚本会依次执行：
1. 构建前端 `frontend`（RSC + SSR + Client 静态资源）；
2. 调用 `ciallo-qjs-pack` 将 `frontend/dist/server` 编译为 QuickJS-NG 字节码（`cmd/server-native/qjs_bundle.gen.{mbt,c}`）并内嵌静态资源（`cmd/server-native/assets.gen.mbt`），同时校验幂等（`--check`）；
3. 编译 `cmd/server-native`（`--target native --release --deny-warn`）。

### 2. 启动服务

Windows：

```powershell
.\_build\native\release\build\unmbt\flow-board\cmd\server-native\server-native.exe `
  --port 8080 `
  --db .\data\flowboard.db `
  --blobs .\data\blobs
```

Linux / macOS：

```bash
./_build/native/release/build/unmbt/flow-board/cmd/server-native/server-native \
  --port 8080 \
  --db ./data/flowboard.db \
  --blobs ./data/blobs
```

启动后访问 `http://127.0.0.1:8080`（API 文档位于 `/docs`，OpenAPI 位于 `/openapi.json`）。

### 3. Native CLI 参数与开发热重载模式

| 参数 | 默认值 | 说明 |
| :--- | :--- | :--- |
| `--port <n>` | `8080` | 监听端口（传 `0` 可自动分配空闲端口） |
| `--db <path>` | `./data/flowboard.db` | SQLite 文件路径（传 `:memory:` 可使用纯内存库） |
| `--blobs <dir>` | `./data/blobs` | 附件本地存储目录 |
| `--dev-proxy <url>` | `""` | 开发态代理至 Vite Dev Server，跳过 QuickJS 字节码缓存 |
| `--e2e` | `false` | 运行内嵌 QuickJS SSR 最小自检并退出 |

前端开发热重载联调（两终端并行）：

```powershell
# 终端 1：启动 Vite / Vinext 开发服务器
bun run --cwd frontend dev

# 终端 2：Native 后端开启 --dev-proxy
.\_build\native\release\build\unmbt\flow-board\cmd\server-native\server-native.exe --port 8080 --dev-proxy http://127.0.0.1:5173
```

---

## 二、JS 运行时启动（Bun / Node.js + 内置 SQLite）

适合直接在 **Bun** 或 **Node.js 22.5+** 上运行，**无需 C 编译链路与 QuickJS-NG**：
- 在 **Bun** 下自动加载内置 `bun:sqlite` 并通过 `Bun.serve` 提供服务；
- 在 **Node.js** 下自动加载内置 `node:sqlite`（`DatabaseSync`）并通过 `node:http` 提供服务；
- SSR 直接在当前 Bun/Node 进程内运行 `frontend/dist/server/index.js`，附件通过 `node:fs/promises` 持久化到本地目录。

### 1. 构建 JS 服务端与前端产物

```powershell
bun scripts/build-js.mjs
```

该脚本会构建 `frontend` 产物，并执行 `moon build cmd/server-js --target js --release --deny-warn` 生成 `_build/js/release/build/unmbt/flow-board/cmd/server-js/server-js.js`。

### 2. 使用 Bun 启动（`bun:sqlite`）

```powershell
bun cmd/server-js/server.mjs `
  --host 127.0.0.1 `
  --port 8080 `
  --db .\data\flowboard-js.db `
  --blobs .\data\blobs-js
```

### 3. 使用 Node.js 启动（`node:sqlite`，需 Node ≥ 22.5）

```powershell
node cmd/server-js/server.mjs `
  --host 127.0.0.1 `
  --port 8080 `
  --db .\data\flowboard-js.db `
  --blobs .\data\blobs-js
```

### 4. CLI 参数与环境变量

| CLI 参数 | 环境变量 | 默认值 | 说明 |
| :--- | :--- | :--- | :--- |
| `--host <ip>` | `HOST` | `127.0.0.1` | 绑定监听地址（容器部署可设 `0.0.0.0`） |
| `--port <n>` | `PORT` | `8080` | 监听端口 |
| `--db <path>` | `FLOWBOARD_DB` | `./data/flowboard-js.db` | SQLite WAL 路径（支持 `:memory:`） |
| `--blobs <dir>` | `FLOWBOARD_BLOBS` | `./data/blobs-js` | 附件本地目录 |
| `--assets <dir>` | `FLOWBOARD_ASSETS` | `frontend/dist/client` | 前端构建静态资源目录 |
| — | `SESSION_SECRET` | 内置开发默认密钥 | 生产务必传入 ≥ 32 字节随机密钥 |
| — | `CSRF_SECRET` | 内置开发默认密钥 | 生产务必传入 ≥ 32 字节随机密钥 |
| — | `FLOWBOARD_ENV` | `development` | 设为 `production` 时开启 `__Host-` Secure Cookie 并关闭 `/docs` |

---

## 三、Cloudflare Workers + D1 + R2 部署

`cmd/worker-cf` 将应用导出为 Cloudflare Workers 标准 `fetch` + `scheduled` 模块（见 [`wrangler.toml`](./wrangler.toml) 与 [`cmd/worker-cf/worker.mjs`](./cmd/worker-cf/worker.mjs)）。

### 1. 构建 Worker 与前端产物

```powershell
bun scripts/build-cf.mjs
```

该脚本会构建 `frontend/dist` 并将 `cmd/worker-cf` 编译为 `_build/js/release/build/unmbt/flow-board/cmd/worker-cf/worker-cf.js`。

### 2. 登录并创建 D1 数据库（R2 可选）

首次部署请在项目根目录 `unmbt/flow-board` 下登录 Cloudflare 并创建 D1 数据库；**默认不启用 R2 对象存储**（未配置 R2 时全部看板、待办与协作功能正常可用，仅附件上传/下载接口返回 `503`）：

```powershell
# 登录 Cloudflare 账号
npx wrangler login

# 1) 创建 D1 数据库（必需）
npx wrangler d1 create flow-board-db

# 2) 如需开启任务附件存储，再创建 R2 桶并取消 wrangler.toml 中 [[r2_buckets]] 的注释（可选）
# npx wrangler r2 bucket create flow-board-blobs
```

将命令输出中的 `database_id` 填入项目根目录 [`wrangler.toml`](./wrangler.toml)：

```toml
[[d1_databases]]
binding = "DB"
database_name = "flow-board-db"
database_id = "<替换为你的真实 D1 database_id>"
migrations_dir = "migrations"
```

### 3. 执行 D1 数据库迁移（`migrations/0001~0003`）

```powershell
# 本地开发 D1 执行迁移
npx wrangler d1 migrations apply flow-board-db --local

# 线上生产 D1 执行迁移
npx wrangler d1 migrations apply flow-board-db --remote
```

### 4. 配置生产环境 Secrets

线上务必设置独立的 `SESSION_SECRET` 与 `CSRF_SECRET`（建议 32 字节以上随机字符串）：

```powershell
npx wrangler secret put SESSION_SECRET
npx wrangler secret put CSRF_SECRET
```

### 5. 本地 `wrangler dev` 联调

> **提示**：[`wrangler.toml`](./wrangler.toml) 中 `[vars]` 默认设 `FLOWBOARD_ENV = "production"`（会强制签发 `Secure` Cookie）。在本地 HTTP（`http://127.0.0.1:8787`）联调时，请先复制模板生成本地变量文件（或直接通过 `--var FLOWBOARD_ENV:development` 覆盖）：

```powershell
# 方式 1：复制本地开发变量模板（包含 FLOWBOARD_ENV=development 及本地密钥）
copy .dev.vars.example .dev.vars
npx wrangler dev

# 方式 2：命令行直接覆盖
npx wrangler dev --var FLOWBOARD_ENV:development
```

### 6. 发布预检与上线

发布前可执行本地 `--dry-run` 预检打包体积、资源绑定与源码映射，确认无误后正式部署：

```powershell
# 可选：离线预检构建与绑定配置
npx wrangler deploy --dry-run

# 正式发布至 Cloudflare Workers
npx wrangler deploy
```

上线配置说明：
- **静态资源**：`[assets]` 直接托管 `frontend/dist/client` 下的 JS/CSS，不消耗 Worker 计算时长；
- **定时维护**：`[triggers]` 配有 `crons = ["*/15 * * * *"]`，每 15 分钟自动触发 [`create_cf_scheduled`](file:///D:/project/moonbit/unmbt/flow-board/cmd/worker-cf/worker.mbt) 执行超过 30 天回收站物理清理、过期锁/心跳租约清理与 24h 临期 `due_soon` 通知扫描。

---

## 常用开发、契约检查与 E2E 验收命令

以下命令均可在 `unmbt/flow-board` 目录下运行（从仓库上层执行时加 `-C unmbt/flow-board` / 目录前缀）：

```powershell
# 1. 契约生成与防漂移检查（#ciallo.schema -> schema.gen.mbt -> openapi.json -> api.client.ts）
bun scripts/gen-contracts.mjs
bun scripts/gen-contracts.mjs --check

# 2. MoonBit 格式化、双目标严格检查与单测（含 D1GuardDriver 约束守卫）
moon fmt --check
moon check --target native --deny-warn
moon check --target js --deny-warn
moon test packages/domain packages/ports packages/repo packages/service packages/app --target native --deny-warn
moon test packages/domain packages/ports --target js --deny-warn

# 3. 前端类型检查与 quick-parse 单测
bun run --cwd frontend typecheck
bun test --cwd frontend

# 4. 四运行时全链路端到端验收（Native+SQLite / Bun+bun:sqlite / Node+node:sqlite / Cloudflare+D1+R2）
# （需先执行 build-native.mjs / build-js.mjs / build-cf.mjs 生成最新产物）
bun scripts/run-e2e.mjs
```
