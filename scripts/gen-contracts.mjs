#!/usr/bin/env bun
import { spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import { resolve } from "node:path";

const ROOT = resolve(import.meta.dir, "..");
const CIALLO_ROOT = resolve(ROOT, "../ciallo");
const GEN_WASM = resolve(
  CIALLO_ROOT,
  "_build/wasm/debug/build/unmbt/ciallo-gen/cmd/ciallo-gen/ciallo-gen.wasm",
);
const IS_WIN = process.platform === "win32";
const checkOnly = process.argv.includes("--check");

function run(cmd, args, cwd = ROOT) {
  const pretty = `${cmd} ${args.join(" ")}`;
  console.log(`==> ${pretty}`);
  const res = spawnSync(cmd, args, {
    cwd,
    stdio: "inherit",
    shell: IS_WIN && (cmd === "moon" || cmd === "moonrun" || cmd === "bun"),
  });
  if (res.error) throw res.error;
  if (res.status !== 0) {
    throw new Error(`Command failed (${res.status}): ${pretty}`);
  }
}

if (!existsSync(GEN_WASM)) {
  run("moon", ["build", "packages/gen/cmd/ciallo-gen", "--target", "wasm"], CIALLO_ROOT);
}

const schemaArgs = [
  GEN_WASM,
  "schema",
  resolve(ROOT, "packages/contract/dto.mbt"),
  "-o",
  resolve(ROOT, "packages/contract/dto.schema.gen.mbt"),
];
if (checkOnly) schemaArgs.push("--check");
run("moonrun", schemaArgs);

// Run packages/app test which also asserts/updates openapi.json snapshot
run("moon", ["test", "packages/app", "--target", "native", "--deny-warn"], ROOT);

const edenArgs = [
  GEN_WASM,
  "eden",
  "--from",
  resolve(ROOT, "openapi.json"),
  "--target",
  "ts",
  "-o",
  resolve(ROOT, "frontend/lib/api.client.ts"),
];
if (checkOnly) edenArgs.push("--check");
run("moonrun", edenArgs);
