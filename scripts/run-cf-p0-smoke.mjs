#!/usr/bin/env bun
import { resolve } from "node:path";
import {
  applyMigrationsToD1Shim,
  createD1Shim,
  createMemoryR2Bucket,
  createStaticAssetsShim,
} from "./cf-runtime-harness.mjs";

const ROOT = resolve(import.meta.dir, "..");
const d1 = createD1Shim(":memory:");
applyMigrationsToD1Shim(d1, resolve(ROOT, "migrations"));

const env = {
  FLOWBOARD_ENV: "development",
  SESSION_SECRET: "flowboard-cf-smoke-session-secret-32",
  CSRF_SECRET: "flowboard-cf-smoke-csrf-secret-32b",
  DB: d1,
  BLOBS: createMemoryR2Bucket(),
  ASSETS: createStaticAssetsShim(resolve(ROOT, "frontend/dist/client")),
};

const ctx = {
  waitUntil() {},
  passThroughOnException() {},
};

const { default: worker } = await import(resolve(ROOT, "cmd/worker-cf/worker.mjs"));

const healthResp = await worker.fetch(new Request("http://127.0.0.1/api/v1/health"), env, ctx);
if (healthResp.status !== 200) {
  throw new Error(`Expected 200 on CF /api/v1/health, got ${healthResp.status}`);
}
const healthJson = await healthResp.json();
if (healthJson.runtime !== "cloudflare-d1") {
  throw new Error(`Expected cloudflare-d1 runtime, got ${JSON.stringify(healthJson)}`);
}

const homeResp = await worker.fetch(new Request("http://127.0.0.1/"), env, ctx);
if (homeResp.status !== 200) {
  throw new Error(`Expected 200 on CF / SSR, got ${homeResp.status}`);
}
const homeHtml = await homeResp.text();
if (!homeHtml.includes('data-app="flow-board"') || !homeHtml.includes('data-runtime="cloudflare-d1"')) {
  throw new Error(`CF SSR HTML missing expected markers. Got:\n${homeHtml}`);
}

console.log(`FLOWBOARD_CF_P0_OK html_bytes=${homeHtml.length}`);
