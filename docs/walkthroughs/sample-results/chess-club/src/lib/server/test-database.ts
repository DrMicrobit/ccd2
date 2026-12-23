import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { onTestFinished } from 'vitest';
import { migrateDatabase, openDatabase, type Database } from './db/open';

/** A new database file, built from the migrations. It is deleted after the test. */
export async function createTestDatabase(): Promise<Database> {
	const directory = mkdtempSync(path.join(tmpdir(), 'chess-club-'));
	const db = openDatabase(`file:${path.join(directory, 'test.db')}`);
	onTestFinished(() => {
		db.$client.close();
		rmSync(directory, { recursive: true, force: true });
	});
	await migrateDatabase(db);
	return db;
}
