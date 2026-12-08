#!/usr/bin/env bun
import { spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import { resolve } from "node:path";

const ROOT = resolve(import.meta.dir, "..");
const CIALLO_ROOT = resolve(ROOT, "../ciallo");
const FRONTEND_DIR = resolve(ROOT, "frontend");
const NATIVE_DIR = resolve(ROOT, "cmd/server-native");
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

function resolvePackBin() {
  const exe = resolve(
    CIALLO_ROOT,
    "_build/native/release/build/unmbt/ciallo-ssr-qjs/cmd/ciallo-qjs-pack/ciallo-qjs-pack.exe",
  );
  if (existsSync(exe)) return exe;
  const bin = resolve(
    CIALLO_ROOT,
    "_build/native/release/build/unmbt/ciallo-ssr-qjs/cmd/ciallo-qjs-pack/ciallo-qjs-pack",
  );
  if (existsSync(bin)) return bin;
  run("moon", ["build", "packages/ssr-qjs/cmd/ciallo-qjs-pack", "--target", "native", "--release"], CIALLO_ROOT);
  return existsSync(exe) ? exe : bin;
}

run("bun", ["run", "build"], FRONTEND_DIR);

const packBin = resolvePackBin();
const esmArgs = [
  "--dir",
  resolve(FRONTEND_DIR, "dist/server"),
  "--entry",
  "/index.js",
  "--out",
  resolve(NATIVE_DIR, "qjs_bundle.gen.mbt"),
  "--c-out",
  resolve(NATIVE_DIR, "qjs_bundle.gen.c"),
  "--c-prefix",
  "flowboard_qjs",
];
run(packBin, esmArgs);
if (checkOnly) run(packBin, [...esmArgs, "--check"]);

const assetArgs = [
  "--assets-only",
  "--dir",
  resolve(FRONTEND_DIR, "dist/client"),
  "--out",
  resolve(NATIVE_DIR, "assets.gen.mbt"),
];
run(packBin, assetArgs);
if (checkOnly) run(packBin, [...assetArgs, "--check"]);

run("moon", ["build", "cmd/server-native", "--target", "native", "--release", "--deny-warn"], ROOT);
