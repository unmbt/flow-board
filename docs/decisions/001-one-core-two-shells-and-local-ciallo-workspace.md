# ADR-001：一核双壳分层与 `moon.work` 本地相对路径联调 `../ciallo`

- **状态**：Accepted
- **日期**：2026-12-08
- **关联需求**：`REQ-FB-INFRA-01`

## 背景

FlowBoard 需要同时在 **Native + SQLite** 与 **Cloudflare Workers + D1** 运行，并且当前处于与 `unmbt/ciallo` 同步打磨阶段——若在全栈开发中暴露出 `ciallo` 框架层 Bug 或能力缺口，希望能够直接修改 `../ciallo/packages/*` 源码并立即在 FlowBoard 中验证生效。

## 决策

1. **一核双壳物理隔离**：
   - `packages/{domain,contract,ports,repo,service,app}` 全部声明 `supported_targets = "-all+native+js"`，**严禁任何 `#cfg(target=...)` 与平台驱动依赖**；
   - `cmd/server-native`（`-all+native`，`executable`）与 `cmd/worker-cf`（`-all+js`，`foreign_library` + ESM）只负责组装各自的数据库驱动、SSR 引擎、对象存储和后台调度。
2. **基于 `moon.work` 的本地相对路径联调**：
   - 经 `moon 0.1.20261126` 实测，新版 `moon.mod` DSL 不支持内联 `{ path: ... }`，而是通过根 `flow-board/moon.work` 的 `members = [ ".", "../ciallo/packages/webstd", ... ]` 将本地 `ciallo` 包纳入工作区；
   - `flow-board/moon.mod` 按精确版本号声明 `import { "unmbt/ciallo@0.3.0", ... }`，`moon` 工具链自动优先解析 `moon.work` 内的本地源码目录。

## 影响与约束

- **收益**：修改 `../ciallo` 后零发版即可即时回归 `flow-board`；未来发版独立部署时，仅需移除 `moon.work` 中的 `../ciallo/*` 成员条目即可无痛切回 mooncakes 远端版本。
- **约束**：修改 `../ciallo` 代码时必须同步遵守 `../ciallo/AGENTS.md` 的 Tier 分层与 `--deny-warn` 门禁，并在 `../ciallo` 侧独立提交。
