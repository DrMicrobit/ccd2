import type { ServerInit } from '@sveltejs/kit/hooks';
import { EXAMPLE_DATA } from '$app/env/private';
import { localDay } from '#lib/day.ts';
import { db } from '#lib/server/db/index.ts';
import { migrateDatabase } from '#lib/server/db/open.ts';
import { fillWithExampleData } from '#lib/server/example-data.ts';

export const init: ServerInit = async () => {
	await migrateDatabase(db);
	if (EXAMPLE_DATA) await fillWithExampleData(db, localDay(new Date()));
};
