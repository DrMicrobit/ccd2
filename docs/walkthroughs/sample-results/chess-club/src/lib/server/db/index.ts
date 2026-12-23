import { building } from '$app/env';
import { DATABASE_URL } from '$app/env/private';
import { openDatabase } from './open';

if (!DATABASE_URL) throw new Error('DATABASE_URL is not set');

// "pnpm build" runs this file too, and must not touch the games
export const db = openDatabase(building ? ':memory:' : DATABASE_URL);
