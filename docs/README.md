# FlowBoard 文档总览（SDD 工程入口）

> **项目名称**：FlowBoard（`unmbt/flow-board`）—— 轻量级多用户待办与共享看板工作台  
> **技术底座**：[`unmbt/ciallo`](../../ciallo) 全栈框架（本地相对路径联调）+ React 19 / Vinext WinterTC SSR  
> **运行目标**：**Native + SQLite (WAL 单二进制)** ＆ **Cloudflare Workers + D1 (+ R2)**  
> **开发范式**：Specification-Driven Development（SDD，规格与契约先行）

---

## 1. 文档导航与阅读顺序

进入本仓库开发或审查前，请按以下顺序加载文档：

| 序号 | 文档路径 | 核心职责 | 适用时机 |
| :--- | :--- | :--- | :--- |
| 1 | [`prd.md`](./prd.md) | 产品需求原文：产品定位、核心模块、三栏界面规范、交互与防呆规则 | 理解产品体验与业务背景 |
| 2 | [`sdd.md`](./sdd.md) | **SDD 开发规范**：需求追踪、五步交付节奏、MoonBit `v1.0.0-rc1+` 红线、D1-Safe 纪律、React/WinterTC 规范及 `ciallo` 协同修改流程 | 编写任何代码或测试前必读 |
| 3 | [`spec/requirements.md`](./spec/requirements.md) | **需求规格与验收矩阵（`REQ-FB-*`）**：将 PRD 拆解为可验证、可追踪的工程需求条目与验收证据台账 | 冻结需求、编写验收测试、回写进度 |
| 4 | [`spec/architecture.md`](./spec/architecture.md) | **系统架构与数据库设计**：一核双壳拓扑、`moon.work` 本地联调、Ciallo 管线、SQLite/D1 双引擎设计、完整 DDL Schema、Ports 抽象与双端 SSR 打包 | 搭建工程、修改表结构或跨端适配 |
| 5 | [`spec/api-and-contracts.md`](./spec/api-and-contracts.md) | **API 与数据契约**：`/api/v1/*` 路由表、`#ciallo.schema` DTO 规范、错误与防呆状态码、在场/编辑锁轮询协议 | 开发后端路由、生成 OpenAPI/Eden SDK、联调前端 |
| 6 | [`decisions/README.md`](./decisions/README.md) | **架构决策记录（ADR-001 ~ ADR-004）**：记录不可轻易推翻的关键技术选型及演进路径 | 评审架构边界或提出重大变更 |
| 7 | [`plan.md`](./plan.md) | **分阶段实施计划（Phase 0 ~ Phase 7）**：里程碑拆解、依赖次序、每阶段门禁与双端验收命令 | 推进日常开发与阶段验收 |

---

## 2. 已确认的工具链与环境基线

| 维度 | 基线要求 | 说明 |
| :--- | :--- | :--- |
| **MoonBit 工具链** | `moon 0.1.20261126+`（`v1.0.0-rc1+`） | 使用 `moon.work`、`moon.mod`、`moon.pkg` 新版 DSL；禁止 `moon.mod.json`/`moon.pkg.json` |
| **Ciallo 框架依赖** | 本地相对路径 `../ciallo/packages/*` | 通过 `flow-board/moon.work` `members` 挂载，支持与 `ciallo` 同仓即时修改联调 |
| **前端与打包工具** | Bun 1.2+ / Vite 8+ / React 19 / Vinext | 遵循 WinterTC（ECMA-429）标准，零 Node 磁盘 I/O 运行时依赖 |
| **Cloudflare 工具** | Wrangler 4+ | 用于本地 D1/R2 模拟（`wrangler dev`）、D1 迁移与生产部署 |
| **支持目标矩阵** | 业务核 `-all+native+js`；Native 壳 `-all+native`；CF 壳 `-all+js` | 禁止无意义引入 `wasm`/`wasm-gc` 目标导致驱动冲突 |

---

## 3. 文档状态标记约定

* `Draft`：草案，尚未冻结，允许大幅调整。
* `Accepted`：已冻结契约，进入实现期必须严格遵守；变更须先补写 ADR 或更新 Spec。
* `Implemented`：已完成实现并通过对应阶段的测试与双端门禁，并附验证命令/测试文件证据。
* `Deferred`：明确延期至二期（如 WebSocket / Cloudflare Durable Objects 实时升级、周期性重复任务、日历视图）。
