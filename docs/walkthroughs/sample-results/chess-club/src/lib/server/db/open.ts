import { createClient } from '@libsql/client';
import { drizzle } from 'drizzle-orm/libsql';
import { migrate } from 'drizzle-orm/libsql/migrator';
import * as schema from './schema';

export function openDatabase(url: string) {
	return drizzle(createClient({ url }), { schema });
}

export type Database = ReturnType<typeof openDatabase>;

/** Brings the tables up to date. Safe to call at every start. */
export async function migrateDatabase(db: Database): Promise<void> {
	await migrate(db, { migrationsFolder: 'drizzle' });
}
