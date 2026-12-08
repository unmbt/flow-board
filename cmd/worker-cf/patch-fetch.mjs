import { AsyncLocalStorage } from "node:async_hooks";

globalThis.AsyncLocalStorage ??= AsyncLocalStorage;

export const loopbackAls = new AsyncLocalStorage();

if (!globalThis.__flowboardFetchPatched) {
  const origFetch = globalThis.fetch.bind(globalThis);
  globalThis.fetch = (input, init) => {
    const url =
      typeof input === "string"
        ? input
        : input instanceof URL
          ? input.href
          : input.url;
    const lb = loopbackAls.getStore();
    if (
      lb &&
      (url.startsWith("http://ciallo.internal") ||
        (url.startsWith("/") && !url.startsWith("//")))
    ) {
      return lb(input, init);
    }
    return origFetch(input, init);
  };
  globalThis.__flowboardFetchPatched = true;
}
