import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { loopbackAls } from "../worker-cf/patch-fetch.mjs";
import ssrEntry from "../../frontend/dist/server/index.js";
import { start_js_server } from "../../_build/js/release/build/unmbt/flow-board/cmd/server-js/server-js.js";

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(HERE, "../..");

const args = process.argv.slice(2);
let host = process.env.HOST || "127.0.0.1";
let port = Number(process.env.PORT || 8080);
let dbPath = process.env.FLOWBOARD_DB || resolve(ROOT, "data/flowboard-js.db");
let blobDir = process.env.FLOWBOARD_BLOBS || resolve(ROOT, "data/blobs-js");
let assetsDir =
  process.env.FLOWBOARD_ASSETS || resolve(ROOT, "frontend/dist/client");

for (let i = 0; i < args.length; i++) {
  if (args[i] === "--host" && i + 1 < args.length) {
    host = args[++i];
  } else if (args[i] === "--port" && i + 1 < args.length) {
    port = Number(args[++i]);
  } else if (args[i] === "--db" && i + 1 < args.length) {
    dbPath = args[++i];
  } else if (args[i] === "--blobs" && i + 1 < args.length) {
    blobDir = args[++i];
  } else if (args[i] === "--assets" && i + 1 < args.length) {
    assetsDir = args[++i];
  }
}

const sessionSecret = process.env.SESSION_SECRET || "";
const csrfSecret = process.env.CSRF_SECRET || "";
const secureCookies = process.env.FLOWBOARD_ENV === "production";

const ssrAdapter = {
  fetch(req, env, ctx) {
    return loopbackAls.run(env.fetch, () => ssrEntry(req, env, ctx));
  },
};

await start_js_server(
  ssrAdapter,
  host,
  port,
  dbPath,
  blobDir,
  assetsDir,
  sessionSecret,
  csrfSecret,
  secureCookies,
);
