import { describe, expect, it } from 'vitest';
import { exampleGames, fillWithExampleData } from './example-data';
import { readGames } from './games';
import { addPlayer, readPlayers } from './players';
import { createTestDatabase } from './test-database';

describe('exampleGames', () => {
	it.each([
		['2026-12-23', '2026-12-17'],
		['2026-12-24', '2026-12-24']
	])('are on 12 Thursdays, seen from %s until %s', (today, lastThursday) => {
		const dates = [...new Set(exampleGames(today).map(({ date }) => date))];
		expect(dates).toHaveLength(12);
		expect(dates.at(-1)).toBe(lastThursday);
		expect(dates.every((date) => new Date(date).getUTCDay() === 4)).toBe(true);
	});
});

describe('fillWithExampleData', () => {
	it('enters games with all results, also of guests, and a member without a game', async () => {
		const db = await createTestDatabase();
		await fillWithExampleData(db, '2026-12-23');
		const games = await readGames(db);
		const players = await readPlayers(db);

		expect(new Set(games.map(({ result }) => result)).size).toBe(3);
		const active = new Set(games.flatMap(({ whiteId, blackId }) => [whiteId, blackId]));
		expect(players.filter(({ id, isMember }) => !isMember && active.has(id))).toHaveLength(2);
		expect(players.filter(({ id }) => !active.has(id)).map(({ name }) => name)).toEqual([
			'Nora Newcomer'
		]);
	});

	it('never adds to a database that has players', async () => {
		const db = await createTestDatabase();
		await addPlayer(db, { name: 'Anne', isMember: true });
		await fillWithExampleData(db, '2026-12-23');
		expect(await readPlayers(db)).toHaveLength(1);
		expect(await readGames(db)).toHaveLength(0);
	});
});
