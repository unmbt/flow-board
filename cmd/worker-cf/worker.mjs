import { loopbackAls } from "./patch-fetch.mjs";
import ssrEntry from "../../frontend/dist/server/index.js";
import {
  create_fetch,
  create_scheduled,
} from "../../_build/js/release/build/unmbt/flow-board/cmd/worker-cf/worker-cf.js";

const ssrAdapter = {
  fetch(req, env, ctx) {
    return loopbackAls.run(env.fetch, () => ssrEntry(req, env, ctx));
  },
};

let cachedFetch = null;
let cachedEnvKey = "";
const scheduledHandler = create_scheduled();

function getFetchHandler(env) {
  const sessionSecret = env?.SESSION_SECRET || "";
  const csrfSecret = env?.CSRF_SECRET || "";
  const secureCookies = env?.FLOWBOARD_ENV === "production";
  const key = `${secureCookies}:${sessionSecret}:${csrfSecret}`;
  if (!cachedFetch || cachedEnvKey !== key) {
    cachedFetch = create_fetch(ssrAdapter, secureCookies, sessionSecret, csrfSecret);
    cachedEnvKey = key;
  }
  return cachedFetch;
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (
      env?.ASSETS &&
      (url.pathname.startsWith("/_next/") ||
        url.pathname.startsWith("/assets/") ||
        url.pathname === "/favicon.ico")
    ) {
      const assetResp = await env.ASSETS.fetch(request);
      if (assetResp.status !== 404) {
        return assetResp;
      }
    }
    return getFetchHandler(env)(request, env, ctx);
  },
  async scheduled(controller, env, ctx) {
    return scheduledHandler(controller, env, ctx);
  },
};
