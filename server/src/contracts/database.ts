/**
 * SOLID Dependency Inversion Principle (DIP):
 * Business logic and repositories depend exclusively on IDatabaseAdapter,
 * never directly on Cloudflare D1Database or Node SQLite.
 */
export type SqlValue = string | number | null;

export interface RunResult {
  readonly changes: number;
}

export interface IDatabaseAdapter {
  execScript(sql: string): Promise<void>;
  queryAll<T extends Record<string, unknown>>(sql: string, params?: readonly SqlValue[]): Promise<T[]>;
  queryFirst<T extends Record<string, unknown>>(sql: string, params?: readonly SqlValue[]): Promise<T | null>;
  execute(sql: string, params?: readonly SqlValue[]): Promise<RunResult>;
  batch(statements: ReadonlyArray<{ sql: string; params?: readonly SqlValue[] }>): Promise<void>;
}
