#!/usr/bin/env bun
import { spawnSync } from "node:child_process";
import { resolve } from "node:path";

const ROOT = resolve(import.meta.dir, "..");
const FRONTEND_DIR = resolve(ROOT, "frontend");
const IS_WIN = process.platform === "win32";

function run(cmd, args, cwd = ROOT) {
  const pretty = `${cmd} ${args.join(" ")}`;
  console.log(`==> ${pretty}`);
  const res = spawnSync(cmd, args, {
    cwd,
    stdio: "inherit",
    shell: IS_WIN && (cmd === "moon" || cmd === "bun"),
  });
  if (res.error) throw res.error;
  if (res.status !== 0) {
    throw new Error(`Command failed (${res.status}): ${pretty}`);
  }
}

run("bun", ["run", "build"], FRONTEND_DIR);
run("moon", ["build", "cmd/server-js", "--target", "js", "--release", "--deny-warn"], ROOT);
