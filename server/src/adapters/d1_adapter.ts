import type { IDatabaseAdapter, RunResult, SqlValue } from '../contracts/database.ts';

export interface D1PreparedStatementLike {
  bind(...values: unknown[]): D1PreparedStatementLike;
  all<T = Record<string, unknown>>(): Promise<{ results?: T[] }>;
  first<T = Record<string, unknown>>(): Promise<T | null>;
  run(): Promise<{ meta?: { changes?: number } }>;
}

export interface D1DatabaseLike {
  prepare(query: string): D1PreparedStatementLike;
  batch(statements: D1PreparedStatementLike[]): Promise<unknown[]>;
  exec(query: string): Promise<unknown>;
}

export class D1DatabaseAdapter implements IDatabaseAdapter {
  private readonly db: D1DatabaseLike;

  constructor(db: D1DatabaseLike) {
    this.db = db;
  }

  async execScript(sql: string): Promise<void> {
    const statements = sql
      .split(';')
      .map((s) =>
        s
          .split('\n')
          .filter((line) => !line.trim().startsWith('--'))
          .join('\n')
          .trim(),
      )
      .filter((s) => s.length > 0);
    if (statements.length === 0) return;
    await this.db.batch(statements.map((stmt) => this.db.prepare(stmt)));
  }

  async queryAll<T extends Record<string, unknown>>(
    sql: string,
    params: readonly SqlValue[] = [],
  ): Promise<T[]> {
    const stmt = params.length > 0 ? this.db.prepare(sql).bind(...params) : this.db.prepare(sql);
    const res = await stmt.all<T>();
    return res.results ?? [];
  }

  async queryFirst<T extends Record<string, unknown>>(
    sql: string,
    params: readonly SqlValue[] = [],
  ): Promise<T | null> {
    const stmt = params.length > 0 ? this.db.prepare(sql).bind(...params) : this.db.prepare(sql);
    const row = await stmt.first<T>();
    return row ?? null;
  }

  async execute(sql: string, params: readonly SqlValue[] = []): Promise<RunResult> {
    const stmt = params.length > 0 ? this.db.prepare(sql).bind(...params) : this.db.prepare(sql);
    const res = await stmt.run();
    return { changes: Number(res.meta?.changes ?? 0) };
  }

  async batch(
    statements: ReadonlyArray<{ sql: string; params?: readonly SqlValue[] }>,
  ): Promise<void> {
    if (statements.length === 0) return;
    const prepared = statements.map((item) => {
      const p = item.params ?? [];
      return p.length > 0 ? this.db.prepare(item.sql).bind(...p) : this.db.prepare(item.sql);
    });
    await this.db.batch(prepared);
  }
}
