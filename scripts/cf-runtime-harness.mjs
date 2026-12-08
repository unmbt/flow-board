import { existsSync, readdirSync, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { Database } from "bun:sqlite";

export function createD1Shim(sqlitePath = ":memory:") {
  const sqlite = new Database(sqlitePath);
  sqlite.exec("PRAGMA foreign_keys = ON;");

  function makeStmt(sql, bound = []) {
    if (bound.length > 100) {
      throw new Error(`D1_ERROR: too many SQL variables (${bound.length} > 100): ${sql.slice(0, 120)}`);
    }
    return {
      sql,
      bound,
      bind(...args) {
        return makeStmt(sql, args);
      },
      async raw(opts = {}) {
        const stmt = sqlite.query(sql);
        const rows = stmt.all(...bound);
        if (rows.length === 0) return [];
        const cols = Object.keys(rows[0]);
        const values = rows.map((r) => cols.map((c) => r[c]));
        if (opts && opts.columnNames) {
          return [cols, ...values];
        }
        return values;
      },
      async all() {
        const stmt = sqlite.query(sql);
        const results = stmt.all(...bound);
        return { success: true, results };
      },
      async run() {
        const stmt = sqlite.query(sql);
        const info = stmt.run(...bound);
        return {
          success: true,
          meta: {
            changes: info?.changes ?? 0,
            last_row_id: info?.lastInsertRowid ?? null,
          },
        };
      },
    };
  }

  return {
    sqlite,
    prepare(sql) {
      return makeStmt(sql, []);
    },
    async batch(stmts) {
      const tx = sqlite.transaction(() => {
        const out = [];
        for (const s of stmts) {
          const info = sqlite.query(s.sql).run(...s.bound);
          out.push({
            success: true,
            meta: {
              changes: info?.changes ?? 0,
              last_row_id: info?.lastInsertRowid ?? null,
            },
          });
        }
        return out;
      });
      return tx();
    },
    async exec(sql) {
      sqlite.exec(sql);
    },
  };
}

export function createMemoryR2Bucket() {
  const map = new Map();
  return {
    async put(key, value, opts = {}) {
      const bytes = value instanceof Uint8Array ? new Uint8Array(value) : new TextEncoder().encode(String(value));
      map.set(key, {
        data: bytes,
        httpMetadata: {
          contentType: opts?.httpMetadata?.contentType || "application/octet-stream",
        },
      });
    },
    async get(key) {
      const item = map.get(key);
      if (!item) return null;
      return {
        httpMetadata: item.httpMetadata,
        async arrayBuffer() {
          return item.data.buffer.slice(
            item.data.byteOffset,
            item.data.byteOffset + item.data.byteLength,
          );
        },
      };
    },
    async delete(key) {
      map.delete(key);
    },
  };
}

export function applyMigrationsToD1Shim(d1Shim, migrationsDir) {
  const files = readdirSync(migrationsDir)
    .filter((f) => f.endsWith(".sql"))
    .sort();
  for (const f of files) {
    const sql = readFileSync(resolve(migrationsDir, f), "utf8");
    d1Shim.sqlite.exec(sql);
  }
}

export function createStaticAssetsShim(clientDir) {
  return {
    async fetch(request) {
      const url = new URL(request.url);
      const rel = url.pathname.replace(/^\/+/, "");
      const candidate = resolve(clientDir, rel);
      if (candidate.startsWith(clientDir) && existsSync(candidate)) {
        return new Response(Bun.file(candidate));
      }
      return new Response("Not Found", { status: 404 });
    },
  };
}
