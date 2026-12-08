declare module "next/navigation" {
  export function redirect(url: string, type?: "replace" | "push"): never;
  export function notFound(): never;
}

declare module "next/headers" {
  export interface ReadonlyHeaders {
    get(name: string): string | null;
    has(name: string): boolean;
    entries(): IterableIterator<[string, string]>;
  }
  export function headers(): Promise<ReadonlyHeaders>;
}

declare module "bun:test" {
  export function describe(name: string, fn: () => void): void;
  export function test(name: string, fn: () => void | Promise<void>): void;
  export function expect<T>(value: T): {
    toBe(expected: unknown): void;
    toEqual(expected: unknown): void;
    toBeDefined(): void;
  };
}
