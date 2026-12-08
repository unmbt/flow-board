import type { ProblemDetails } from "./api.client";

let cachedCsrfToken = "";

export function readCookie(name: string): string {
  if (typeof document === "undefined") return "";
  const prefix = `${name}=`;
  for (const part of document.cookie.split(";")) {
    const trimmed = part.trim();
    if (trimmed.startsWith(prefix)) {
      return decodeURIComponent(trimmed.slice(prefix.length));
    }
  }
  return "";
}

export function setCachedCsrfToken(tok: string): void {
  if (tok) cachedCsrfToken = tok;
}

export async function ensureCsrfToken(): Promise<string> {
  const fromCookie = readCookie("fb_csrf") || readCookie("__Host-fb_csrf");
  if (fromCookie) {
    cachedCsrfToken = fromCookie;
    return fromCookie;
  }
  if (cachedCsrfToken) return cachedCsrfToken;
  try {
    const resp = await fetch("/api/v1/auth/csrf", { credentials: "same-origin" });
    if (resp.ok) {
      const json = (await resp.json()) as { csrf_token?: string };
      if (json.csrf_token) {
        cachedCsrfToken = json.csrf_token;
        return json.csrf_token;
      }
    }
  } catch {
    // fallback empty
  }
  return "";
}

export async function apiFetch<T = unknown>(
  path: string,
  init: RequestInit = {},
): Promise<{
  ok: boolean;
  status: number;
  data?: T;
  problem?: ProblemDetails;
}> {
  const method = (init.method || "GET").toUpperCase();
  const headers = new Headers(init.headers);
  if (method !== "GET" && method !== "HEAD" && method !== "OPTIONS") {
    const csrf =
      headers.get("x-csrf-token") ||
      readCookie("fb_csrf") ||
      readCookie("__Host-fb_csrf") ||
      (await ensureCsrfToken());
    if (csrf && !headers.has("x-csrf-token")) {
      headers.set("x-csrf-token", csrf);
    }
  }
  if (
    init.body &&
    typeof init.body === "string" &&
    !headers.has("content-type")
  ) {
    headers.set("content-type", "application/json");
  }
  const resp = await fetch(path, {
    ...init,
    headers,
    credentials: "same-origin",
  });
  if (resp.status === 204) {
    return { ok: true, status: 204 };
  }
  const text = await resp.text();
  let parsed: unknown = undefined;
  try {
    parsed = text ? JSON.parse(text) : undefined;
  } catch {
    parsed = undefined;
  }
  if (!resp.ok) {
    const fallbackProblem: ProblemDetails = {
      type: "about:blank",
      title: resp.statusText || "Request failed",
      status: resp.status,
      detail: text || resp.statusText || "Request failed",
      code: "HTTP_ERROR",
    };
    return {
      ok: false,
      status: resp.status,
      problem:
        parsed && typeof parsed === "object"
          ? (parsed as ProblemDetails)
          : fallbackProblem,
    };
  }
  return { ok: true, status: resp.status, data: parsed as T };
}
