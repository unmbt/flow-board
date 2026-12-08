#!/usr/bin/env bun
import { spawn } from "node:child_process";
import { mkdtempSync, rmSync } from "node:fs";
import { createServer } from "node:net";
import { tmpdir } from "node:os";
import { resolve } from "node:path";
import {
  applyMigrationsToD1Shim,
  createD1Shim,
  createMemoryR2Bucket,
  createStaticAssetsShim,
} from "./cf-runtime-harness.mjs";

const ROOT = resolve(import.meta.dir, "..");
const NATIVE_EXE = resolve(
  ROOT,
  "_build/native/release/build/unmbt/flow-board/cmd/server-native/server-native.exe",
);
const JS_SERVER = resolve(ROOT, "cmd/server-js/server.mjs");

function assert(cond, msg) {
  if (!cond) {
    throw new Error(`E2E ASSERTION FAILED: ${msg}`);
  }
}

class CookieClient {
  constructor(transport) {
    this.transport = transport;
    this.cookies = new Map();
    this.csrf = "";
  }

  _cookieHeader() {
    if (this.cookies.size === 0) return "";
    return Array.from(this.cookies.entries())
      .map(([k, v]) => `${k}=${v}`)
      .join("; ");
  }

  _ingestSetCookies(headers) {
    const rawList =
      typeof headers.getSetCookie === "function"
        ? headers.getSetCookie()
        : headers.get("set-cookie")
          ? [headers.get("set-cookie")]
          : [];
    for (const line of rawList) {
      if (!line) continue;
      const firstPart = line.split(";")[0];
      const eq = firstPart.indexOf("=");
      if (eq > 0) {
        const name = firstPart.slice(0, eq).trim();
        const val = firstPart.slice(eq + 1).trim();
        if (val === "" || /max-age=0/i.test(line)) {
          this.cookies.delete(name);
        } else {
          this.cookies.set(name, val);
          if (name === "fb_csrf" || name === "__Host-fb_csrf") {
            const dot = val.indexOf(".");
            this.csrf = decodeURIComponent(dot > 0 ? val : val);
          }
        }
      }
    }
  }

  async rawFetch(path, init = {}) {
    const headers = new Headers(init.headers || {});
    const cookieStr = this._cookieHeader();
    if (cookieStr) {
      headers.set("cookie", cookieStr);
    }
    const method = (init.method || "GET").toUpperCase();
    if (method !== "GET" && method !== "HEAD" && method !== "OPTIONS") {
      if (!headers.has("x-csrf-token") && this.csrf) {
        headers.set("x-csrf-token", this.csrf);
      }
      if (!headers.has("sec-fetch-site")) {
        headers.set("sec-fetch-site", "same-origin");
      }
    }
    const resp = await this.transport(path, {
      ...init,
      headers,
      redirect: "manual",
    });
    this._ingestSetCookies(resp.headers);
    return resp;
  }

  async ensureCsrf() {
    const r = await this.rawFetch("/api/v1/auth/csrf");
    assert(r.status === 200, `CSRF fetch expected 200, got ${r.status}`);
    const j = await r.json();
    this.csrf = j.csrf_token;
    return this.csrf;
  }

  async json(path, method, bodyObj) {
    const r = await this.rawFetch(path, {
      method,
      headers:
        bodyObj !== undefined
          ? { "content-type": "application/json" }
          : undefined,
      body: bodyObj !== undefined ? JSON.stringify(bodyObj) : undefined,
    });
    const text = await r.text();
    let data = undefined;
    try {
      data = text ? JSON.parse(text) : undefined;
    } catch {
      data = text;
    }
    return { status: r.status, headers: r.headers, data, text };
  }
}

async function runFullFlow(name, makeClient, expectedRuntime) {
  console.log(`\n=== Running E2E against ${name} ===`);
  const anon = makeClient();
  const alice = makeClient();
  const bob = makeClient();

  // 1. Health & Public SSR + Unauth redirect
  const h = await anon.json("/api/v1/health", "GET");
  assert(h.status === 200, `${name} /health status=${h.status}`);
  assert(
    h.data.runtime === expectedRuntime,
    `${name} expected runtime=${expectedRuntime}, got ${h.data.runtime}`,
  );

  const homeResp = await anon.rawFetch("/");
  assert(homeResp.status === 200, `${name} / expected 200, got ${homeResp.status}`);
  const homeHtml = await homeResp.text();
  assert(
    homeHtml.includes('data-app="flow-board"'),
    `${name} / missing data-app="flow-board"`,
  );
  const cssMatch = /\/_next\/static\/css\/[^"'\s]+\.css/.exec(homeHtml);
  if (cssMatch) {
    const cssResp = await anon.rawFetch(cssMatch[0]);
    assert(cssResp.status === 200, `${name} CSS ${cssMatch[0]} status=${cssResp.status}`);
  }

  const loginPage = await anon.rawFetch("/login");
  assert(loginPage.status === 200, `${name} /login expected 200`);
  const loginHtml = await loginPage.text();
  assert(loginHtml.includes("登录"), `${name} /login missing 登录`);

  const unauthToday = await anon.rawFetch("/app/today");
  assert(
    unauthToday.status === 307 || unauthToday.status === 302,
    `${name} unauth /app/today expected redirect, got ${unauthToday.status}`,
  );

  // 2. Register Alice + SSR Workspace Checks
  await alice.ensureCsrf();
  const regA = await alice.json("/api/v1/auth/register", "POST", {
    email: "alice@e2e.dev",
    password: "password123",
    display_name: "Alice",
  });
  assert(regA.status === 201, `${name} register Alice status=${regA.status}: ${regA.text}`);

  const bootA = (await alice.json("/api/v1/bootstrap", "GET")).data;
  alice.csrf = bootA.csrf_token;
  const sharedId = bootA.shared_projects[0].id;
  const inboxId = bootA.inbox_project_id;

  const ssrToday = await alice.rawFetch("/app/today");
  assert(ssrToday.status === 200, `${name} auth SSR /app/today status=${ssrToday.status}`);
  const ssrTodayHtml = await ssrToday.text();
  assert(
    ssrTodayHtml.includes("今日聚焦") && ssrTodayHtml.includes("Alice"),
    `${name} /app/today missing expected SSR content`,
  );

  const ssrBoard = await alice.rawFetch(`/app/projects/${sharedId}`);
  assert(ssrBoard.status === 200, `${name} SSR /app/projects/:id status=${ssrBoard.status}`);
  const ssrBoardHtml = await ssrBoard.text();
  assert(ssrBoardHtml.includes("FlowBoard"), `${name} SSR board missing FlowBoard`);

  // 3. Task CRUD, Move, Toggle Complete, Delete + Undo Restore
  const board0 = (await alice.json(`/api/v1/projects/${sharedId}/board`, "GET")).data;
  const colTodo = board0.columns[0].id;
  const colDoing = board0.columns[1].id;
  const colDone = board0.columns[3].id;

  const inboxTask = (
    await alice.json(`/api/v1/projects/${inboxId}/tasks`, "POST", {
      title: "SecretKeyOmega Wallet",
    })
  ).data;
  assert(inboxTask && inboxTask.project_id === inboxId, "inbox task create");

  const sharedTask = (
    await alice.json(`/api/v1/projects/${sharedId}/tasks`, "POST", {
      title: "Release PaymentGateway v1",
      column_id: colTodo,
      description_md: "验证签名校验逻辑",
    })
  ).data;

  const moved = await alice.json(`/api/v1/tasks/${sharedTask.id}/move`, "POST", {
    target_column_id: colDoing,
    version: sharedTask.version,
  });
  assert(moved.status === 200 && moved.data.column_id === colDoing, "move task");

  const done = await alice.json(`/api/v1/tasks/${sharedTask.id}/toggle-complete`, "POST", {
    completed: true,
    version: moved.data.version,
  });
  assert(done.status === 200 && done.data.column_id === colDone, "toggle complete -> Done");

  const reopened = await alice.json(`/api/v1/tasks/${sharedTask.id}/toggle-complete`, "POST", {
    completed: false,
    version: done.data.version,
  });
  assert(reopened.status === 200 && reopened.data.column_id === colDoing, "reopen -> Doing");

  // Soft delete + 5s restore
  const delT = await alice.json(`/api/v1/tasks/${sharedTask.id}`, "DELETE");
  assert(delT.status === 200, "soft delete");
  const restT = await alice.json(`/api/v1/tasks/${sharedTask.id}/restore`, "POST");
  assert(restT.status === 200, "restore task");

  // 4. Column Delete Guard (409 COLUMN_NOT_EMPTY -> migrate)
  const tempCol = (
    await alice.json(`/api/v1/projects/${sharedId}/columns`, "POST", {
      name: "待迁移分栏",
    })
  ).data;
  const tempTask = (
    await alice.json(`/api/v1/projects/${sharedId}/tasks`, "POST", {
      title: "迁移校验任务",
      column_id: tempCol.id,
    })
  ).data;
  const delCol409 = await alice.json(
    `/api/v1/projects/${sharedId}/columns/${tempCol.id}`,
    "DELETE",
  );
  assert(delCol409.status === 409, `expected 409 on non-empty column, got ${delCol409.status}`);
  const delColOk = await alice.json(
    `/api/v1/projects/${sharedId}/columns/${tempCol.id}?migrate_to_column_id=${colDoing}`,
    "DELETE",
  );
  assert(delColOk.status === 204, "column migration delete expected 204");
  const migratedTask = (await alice.json(`/api/v1/tasks/${tempTask.id}`, "GET")).data;
  assert(migratedTask.task.column_id === colDoing, "task migrated into colDoing");

  // 5. Invite + SSR /invite/:token + Bob Register & Accept + 423 Edit Lock + /sync Presence
  const inv = (
    await alice.json(`/api/v1/projects/${sharedId}/invites`, "POST", {
      kind: "link",
      preset_role: "member",
      requires_approval: false,
    })
  ).data;

  const ssrInvite = await anon.rawFetch(`/invite/${inv.token}`);
  assert(ssrInvite.status === 200, `${name} SSR /invite/:token status=${ssrInvite.status}`);

  await bob.ensureCsrf();
  const regB = await bob.json("/api/v1/auth/register", "POST", {
    email: "bob@e2e.dev",
    password: "password123",
    display_name: "Bob",
  });
  assert(regB.status === 201, "register Bob");
  const bootB = (await bob.json("/api/v1/bootstrap", "GET")).data;
  bob.csrf = bootB.csrf_token;

  const accB = await bob.json(`/api/v1/invites/${inv.token}/accept`, "POST");
  assert(accB.status === 200 && accB.data.status === "joined", "Bob accept invite");

  await alice.json(`/api/v1/projects/${sharedId}/sync`, "POST", {
    active_task_id: sharedTask.id,
  });
  const syncB = await bob.json(`/api/v1/projects/${sharedId}/sync`, "POST", {
    active_task_id: sharedTask.id,
  });
  assert(
    syncB.status === 200 && syncB.data.online_members.length === 2,
    `${name} expected 2 online members, got ${syncB.data?.online_members?.length}`,
  );

  // Edit lock 423 contention
  const lockA = await alice.json(`/api/v1/tasks/${sharedTask.id}/edit-lock/acquire`, "POST", {
    lease_token: "e2e-tok-a",
  });
  assert(lockA.status === 200, "Alice acquire edit lock");
  const lockB423 = await bob.json(`/api/v1/tasks/${sharedId ? sharedTask.id : ""}/edit-lock/acquire`, "POST", {
    lease_token: "e2e-tok-b",
  });
  assert(lockB423.status === 423, `Bob expected 423 edit lock, got ${lockB423.status}`);
  const relA = await alice.json(`/api/v1/tasks/${sharedTask.id}/edit-lock/release`, "POST", {
    lease_token: "e2e-tok-a",
  });
  assert(relA.status === 204, "Alice release lock");

  // 6. FTS5 Search & Cross-User Privacy Isolation
  const srchA = (await alice.json("/api/v1/search?q=SecretKeyOmega", "GET")).data;
  assert(srchA.items.length === 1, "Alice finds own private task");
  const srchB = (await bob.json("/api/v1/search?q=SecretKeyOmega", "GET")).data;
  assert(srchB.items.length === 0, "Bob MUST NOT see Alice's private task");
  const srchSharedB = (await bob.json("/api/v1/search?q=PaymentGateway", "GET")).data;
  assert(srchSharedB.items.length === 1, "Bob finds shared task via FTS5");

  // 7. Attachments Upload / Download / MIME Reject / Delete
  const badFd = new FormData();
  badFd.append("file", new Blob(["MZ90"], { type: "application/x-msdownload" }), "evil.exe");
  const badUp = await alice.rawFetch(`/api/v1/tasks/${sharedTask.id}/attachments`, {
    method: "POST",
    body: badFd,
  });
  assert(badUp.status === 415, `expected 415 on exe upload, got ${badUp.status}`);

  const pngPayload = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 65, 66]);
  const okFd = new FormData();
  okFd.append("file", new Blob([pngPayload], { type: "image/png" }), "shot.png");
  const okUp = await alice.rawFetch(`/api/v1/tasks/${sharedTask.id}/attachments`, {
    method: "POST",
    body: okFd,
  });
  assert(okUp.status === 201, `expected 201 PNG upload, got ${okUp.status}`);
  const att = await okUp.json();

  const dl = await bob.rawFetch(`/api/v1/attachments/${att.id}/download`);
  assert(dl.status === 200, "Bob download attachment");
  assert(
    dl.headers.get("x-content-type-options") === "nosniff",
    "attachment download requires nosniff",
  );
  const dlBytes = new Uint8Array(await dl.arrayBuffer());
  assert(
    dlBytes.length === pngPayload.length && dlBytes[0] === 0x89 && dlBytes[9] === 66,
    "downloaded attachment bytes match",
  );
  assert((await alice.json(`/api/v1/attachments/${att.id}`, "DELETE")).status === 204, "delete attachment");

  // 8. Batch Update + Member Offboarding Handover (409 MEMBER_HAS_ACTIVE_TASKS)
  const batchRes = await alice.json("/api/v1/tasks/batch", "POST", {
    task_ids: [sharedTask.id],
    op: "assign",
    assignee_id: bootB.user.id,
  });
  assert(batchRes.status === 200 && batchRes.data.updated_count === 1, "batch assign Bob");

  const rem409 = await alice.json(
    `/api/v1/projects/${sharedId}/members/${bootB.user.id}`,
    "DELETE",
  );
  assert(rem409.status === 409, `expected 409 MEMBER_HAS_ACTIVE_TASKS, got ${rem409.status}`);
  const remOk = await alice.json(
    `/api/v1/projects/${sharedId}/members/${bootB.user.id}?handover_mode=reassign&reassign_to_user_id=${bootA.user.id}`,
    "DELETE",
  );
  assert(remOk.status === 204, "member handover reassign remove expected 204");

  console.log(`✅ ${name} E2E PASSED ALL SCENARIOS`);
}

async function pickFreePort() {
  return new Promise((res, rej) => {
    const srv = createServer();
    srv.once("error", rej);
    srv.listen(0, "127.0.0.1", () => {
      const addr = srv.address();
      const port = typeof addr === "object" && addr ? addr.port : 0;
      srv.close(() => res(port));
    });
  });
}

async function runSpawnedServerE2E(label, cmd, prefixArgs, expectedRuntime) {
  const tmpDir = mkdtempSync(resolve(tmpdir(), "flowboard-e2e-"));
  const dbPath = resolve(tmpDir, "flowboard.db");
  const blobDir = resolve(tmpDir, "blobs");
  const freePort = await pickFreePort();
  const baseUrl = `http://127.0.0.1:${freePort}`;

  const proc = spawn(
    cmd,
    [...prefixArgs, "--port", String(freePort), "--db", dbPath, "--blobs", blobDir],
    { stdio: ["ignore", "pipe", "pipe"] },
  );

  let stderrBuf = "";
  let stdoutBuf = "";
  proc.stdout.on("data", (c) => {
    stdoutBuf += c.toString();
  });
  proc.stderr.on("data", (c) => {
    stderrBuf += c.toString();
  });

  try {
    let ready = false;
    const deadline = Date.now() + 20000;
    while (Date.now() < deadline) {
      if (proc.exitCode !== null) {
        throw new Error(`${label} exited prematurely (${proc.exitCode}): stdout=${stdoutBuf} stderr=${stderrBuf}`);
      }
      try {
        const probe = await fetch(`${baseUrl}/api/v1/health`);
        if (probe.status === 200) {
          ready = true;
          break;
        }
      } catch {
        // still starting
      }
      await new Promise((r) => setTimeout(r, 100));
    }
    if (!ready) {
      throw new Error(`Timed out waiting for ${label} at ${baseUrl}/api/v1/health. stdout=${stdoutBuf} stderr=${stderrBuf}`);
    }

    await runFullFlow(
      `${label} (${baseUrl})`,
      () =>
        new CookieClient((path, init) => fetch(`${baseUrl}${path}`, init)),
      expectedRuntime,
    );
  } finally {
    proc.kill();
    await new Promise((r) => {
      const t = setTimeout(r, 2000);
      proc.once("exit", () => {
        clearTimeout(t);
        r();
      });
    });
    try {
      rmSync(tmpDir, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
    } catch {
      // Ignore Windows SQLite WAL handle cleanup delay
    }
  }
}

await runSpawnedServerE2E("Native+SQLite", NATIVE_EXE, [], "native-sqlite");
await runSpawnedServerE2E("Bun+bun:sqlite", "bun", [JS_SERVER], "js-sqlite");
await runSpawnedServerE2E("Node+node:sqlite", "node", [JS_SERVER], "js-sqlite");

// ===== Execute against Runtime 2: Cloudflare Workers + D1 + R2 =====
const d1 = createD1Shim(":memory:");
applyMigrationsToD1Shim(d1, resolve(ROOT, "migrations"));
const cfEnv = {
  FLOWBOARD_ENV: "development",
  SESSION_SECRET: "flowboard-cf-e2e-session-secret-32",
  CSRF_SECRET: "flowboard-cf-e2e-csrf-secret-32by",
  DB: d1,
  BLOBS: createMemoryR2Bucket(),
  ASSETS: createStaticAssetsShim(resolve(ROOT, "frontend/dist/client")),
};
const cfCtx = {
  waitUntil() {},
  passThroughOnException() {},
};

const { default: cfWorker } = await import(resolve(ROOT, "cmd/worker-cf/worker.mjs"));

await runFullFlow(
  "Cloudflare+D1+R2",
  () =>
    new CookieClient((path, init) =>
      cfWorker.fetch(new Request(`http://127.0.0.1${path}`, init), cfEnv, cfCtx),
    ),
  "cloudflare-d1",
);

// Verify Cloudflare cron scheduled handler
await cfWorker.scheduled({ cron: "*/5 * * * *", scheduledTime: Date.now() }, cfEnv, cfCtx);
console.log("✅ Cloudflare+D1 scheduled() cron tick PASSED");
console.log("\n🎉 FLOWBOARD_DUAL_RUNTIME_E2E_OK");
