# ADR-003：采用轨道 B（React 19 + Vinext WinterTC）实现双端 SSR

- **状态**：Accepted
- **日期**：2026-12-08
- **关联需求**：`REQ-FB-INFRA-05`、`REQ-FB-INFRA-07`、`REQ-FB-UI-01`

## 背景

`unmbt/ciallo`（ADR-017）提供纯 MoonBit Rabbita（轨道 A）与现代前端 WinterTC（轨道 B）两条 SSR 路径。FlowBoard PRD 要求高度桌面化的交互工作台：跨列/跨空间拖拽、右侧非阻塞详情抽屉、富文本粘贴上传图、行内自然语言日期/`@`/`#`/`!1-4` 实时解析与退格还原、悬停单键快捷键以及 Shift 多选批量悬浮条。

## 决策

1. **选择轨道 B：React 19 + Vinext (Vite 8) + Tailwind CSS v4 + shadcn/ui**，以 WinterTC（ECMA-429）为运行时约束构建前端 SSR 与客户端产物（参考 `../ciallo/examples/fullstack-vinext`）。样式与组件体系采用 `@tailwindcss/vite` v4 与基于 `radix-ui` 的 shadcn/ui 组件库，编译期生成的静态 CSS/JS 资产直接由 `ciallo-qjs-pack --assets-only`（Native）与 Cloudflare `[assets]`（CF）托管。
2. **三态统一运行模型**：
   - 开发期：Native 后端挂载 `DevProxyEngine` 代理 Vite Dev Server + HMR；
   - Native 生产：通过 `ciallo-qjs-pack` 将 `dist/server` 编译为 QuickJS-NG 字节码与内嵌静态资产，`QjsSsrEngine::from_embedded` 交付**单二进制零 Node 依赖**；
   - Cloudflare 生产：零 QuickJS，`cmd/worker-cf/worker.mjs` 直接导入同一 `dist/server/index.js`，经 `JsNativeModuleEngine::from_esm_handler` 运行在 CF 原生 V8 Isolate。
3. **契约驱动联调**：后端 `#ciallo.schema` → OpenAPI 3.1 → `ciallo-gen eden --target ts` 自动生成 `frontend/lib/api.client.ts`，SSR 内调走 `http://ciallo.internal/api/v1/*`，浏览器走同源 `/api/v1/*`。

## 影响与约束

- **收益**：兼得 React 生态的复杂交互研发效率、MoonBit 后端的强类型契约与 Native 单二进制 / CF Edge 同源部署能力。
- **约束**：前端服务端代码严禁引入 Node 磁盘/网络运行时依赖（仅允许 `node:async_hooks` 的 `AsyncLocalStorage`）；登录态页面统一 `SsrRouteRule::dynamic` 严禁跨用户缓存。
