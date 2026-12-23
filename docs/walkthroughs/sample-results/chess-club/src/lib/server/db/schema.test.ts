import { eq } from 'drizzle-orm';
import { expect, it } from 'vitest';
import { createTestDatabase } from '../test-database';
import type { Database } from './open';
import { game, player } from './schema';

async function withTwoPlayers() {
	const db = await createTestDatabase();
	await db.insert(player).values([
		{ id: 1, name: 'Anne', isMember: true },
		{ id: 2, name: 'Bob', isMember: false }
	]);
	return db;
}

const newGame = {
	date: '2026-12-03',
	whiteId: 1,
	blackId: 2,
	result: 'draw',
	whiteRatingChange: 0
} as const;

const enterWithUnknownPlayer = (db: Pick<Database, 'insert'>) =>
	db.insert(game).values({ ...newGame, blackId: 99 });

const foreignKeyError = { cause: { message: expect.stringContaining('FOREIGN KEY') as string } };
const checkError = { cause: { message: expect.stringContaining('CHECK') as string } };
const uniqueError = { cause: { message: expect.stringContaining('UNIQUE') as string } };

it('accepts a game of two players', async () => {
	const db = await withTwoPlayers();
	await db.insert(game).values(newGame);
	expect(await db.$count(game)).toBe(1);
});

// The client uses several connections, and SQLite's setting for references belongs to a connection
it('refuses a game of an unknown player: before, inside and after a transaction', async () => {
	const db = await withTwoPlayers();
	await expect(enterWithUnknownPlayer(db)).rejects.toMatchObject(foreignKeyError);
	await expect(db.transaction((tx) => enterWithUnknownPlayer(tx))).rejects.toMatchObject(
		foreignKeyError
	);
	await expect(enterWithUnknownPlayer(db)).rejects.toMatchObject(foreignKeyError);
	await expect(
		Promise.all([enterWithUnknownPlayer(db), enterWithUnknownPlayer(db)])
	).rejects.toMatchObject(foreignKeyError);
});

it('refuses to delete a player who has played', async () => {
	const db = await withTwoPlayers();
	await db.insert(game).values(newGame);
	await expect(db.delete(player).where(eq(player.id, 1))).rejects.toMatchObject(foreignKeyError);
});

it('refuses a game of a player against themselves', async () => {
	const db = await withTwoPlayers();
	await expect(db.insert(game).values({ ...newGame, blackId: 1 })).rejects.toMatchObject(
		checkError
	);
});

it('refuses an unknown result', async () => {
	const db = await withTwoPlayers();
	await expect(
		db.insert(game).values({ ...newGame, result: 'lost' as 'draw' })
	).rejects.toMatchObject(checkError);
});

it('refuses an empty name and a name that is taken', async () => {
	const db = await withTwoPlayers();
	await expect(db.insert(player).values({ name: ' ', isMember: true })).rejects.toMatchObject(
		checkError
	);
	await expect(db.insert(player).values({ name: 'ANNE', isMember: true })).rejects.toMatchObject(
		uniqueError
	);
});
