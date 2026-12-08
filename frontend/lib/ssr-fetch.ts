import { headers } from "next/headers";

export interface SsrFetchResult<T> {
  ok: boolean;
  status: number;
  data?: T;
}

export async function ssrFetchJson<T>(
  apiPath: string,
): Promise<SsrFetchResult<T>> {
  try {
    const h = await headers();
    const fwdHeaders: Record<string, string> = {
      "cache-control": "no-store",
    };
    const cookie = h.get("cookie");
    if (cookie) {
      fwdHeaders["cookie"] = cookie;
    }
    const resp = await fetch(`http://ciallo.internal/api/v1${apiPath}`, {
      method: "GET",
      headers: fwdHeaders,
    });
    if (!resp.ok) {
      return { ok: false, status: resp.status };
    }
    const data = (await resp.json()) as T;
    return { ok: true, status: resp.status, data };
  } catch {
    return { ok: false, status: 500 };
  }
}
