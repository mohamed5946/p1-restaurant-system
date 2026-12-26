import { DatabaseSync } from 'node:sqlite';
import type { IDatabaseAdapter, RunResult, SqlValue } from '../contracts/database.ts';

export class NodeSqliteAdapter implements IDatabaseAdapter {
  private readonly db: DatabaseSync;

  constructor(filePath: string = ':memory:') {
    this.db = new DatabaseSync(filePath);
    this.db.exec('PRAGMA foreign_keys = ON;');
  }

  async execScript(sql: string): Promise<void> {
    this.db.exec(sql);
  }

  async queryAll<T extends Record<string, unknown>>(
    sql: string,
    params: readonly SqlValue[] = [],
  ): Promise<T[]> {
    const stmt = this.db.prepare(sql);
    const rows = stmt.all(...params) as Record<string, unknown>[];
    return rows.map((r) => ({ ...r }) as T);
  }

  async queryFirst<T extends Record<string, unknown>>(
    sql: string,
    params: readonly SqlValue[] = [],
  ): Promise<T | null> {
    const stmt = this.db.prepare(sql);
    const row = stmt.get(...params) as Record<string, unknown> | undefined;
    return row ? ({ ...row } as T) : null;
  }

  async execute(sql: string, params: readonly SqlValue[] = []): Promise<RunResult> {
    const stmt = this.db.prepare(sql);
    const res = stmt.run(...params);
    return { changes: Number(res.changes ?? 0) };
  }

  async batch(
    statements: ReadonlyArray<{ sql: string; params?: readonly SqlValue[] }>,
  ): Promise<void> {
    if (statements.length === 0) return;
    this.db.exec('BEGIN IMMEDIATE TRANSACTION;');
    try {
      for (const item of statements) {
        const stmt = this.db.prepare(item.sql);
        stmt.run(...(item.params ?? []));
      }
      this.db.exec('COMMIT;');
    } catch (err) {
      this.db.exec('ROLLBACK;');
      throw err;
    }
  }
}
