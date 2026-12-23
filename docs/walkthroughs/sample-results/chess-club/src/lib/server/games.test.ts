import { describe, expect, it } from 'vitest';
import { ranking } from '../ranking';
import { currentRatings, ratingsByDay } from '../rating';
import type { Database } from './db/open';
import { game } from './db/schema';
import { deleteLatestGame, enterGame, readGames } from './games';
import { addPlayer, makeMember, readPlayers } from './players';
import { createTestDatabase } from './test-database';

const [ANNE, BOB, GUEST] = [1, 2, 3];
const TODAY = '2026-12-23';

async function createClub() {
	const db = await createTestDatabase();
	await addPlayer(db, { name: 'Anne', isMember: true });
	await addPlayer(db, { name: 'Bob', isMember: true });
	await addPlayer(db, { name: 'Gus', isMember: false });
	return db;
}

const input = { whiteId: ANNE, blackId: BOB, result: 'white_wins', date: TODAY };

/** Everything that the pages show */
async function readEverything(db: Database) {
	const games = await readGames(db);
	const ratings = currentRatings(games);
	return {
		games,
		ratings,
		ranking: ranking(await readPlayers(db), ratings),
		chart: ratingsByDay(games)
	};
}

describe('enterGame', () => {
	it('changes the ratings of both players and the ranking', async () => {
		const db = await createClub();
		expect(await enterGame(db, input, TODAY)).toEqual({
			ok: true,
			value: {
				white: { name: 'Anne', rating: 1210, ratingChange: 10 },
				black: { name: 'Bob', rating: 1190, ratingChange: -10 }
			}
		});
		expect((await readEverything(db)).ranking).toEqual([
			{ place: 1, id: ANNE, name: 'Anne', rating: 1210 },
			{ place: 2, id: BOB, name: 'Bob', rating: 1190 }
		]);
	});

	// The example in the PRD: A has 1300, B has 1200
	it.each([
		['white_wins', 1307, 1193],
		['draw', 1297, 1203],
		['black_wins', 1287, 1213]
	])('from 1300 and 1200, %s: %i and %i', async (result, a, b) => {
		const db = await createClub();
		// Brings Anne to 1300 without changing Bob
		await db.insert(game).values({
			date: '2026-12-03',
			whiteId: ANNE,
			blackId: GUEST,
			result: 'white_wins',
			whiteRatingChange: 100
		});
		await enterGame(db, { ...input, result }, TODAY);
		const { ratings } = await readEverything(db);
		expect([ratings.get(ANNE), ratings.get(BOB)]).toEqual([a, b]);
	});

	it('uses the ratings after the game before, also on the same day', async () => {
		const db = await createClub();
		await enterGame(db, input, TODAY);
		// Anne 1210, Bob 1190: she is expected to get 0.529 points. 20 × 0.471 = 9.4
		await enterGame(db, input, TODAY);
		const { ratings, chart } = await readEverything(db);
		expect([ratings.get(ANNE), ratings.get(BOB)]).toEqual([1219, 1181]);
		expect(chart.get(ANNE)).toEqual([{ date: TODAY, rating: 1219 }]);
	});

	it.each([
		['the same player twice', { blackId: ANNE }, 'Anne cannot play against themselves'],
		['no White', { whiteId: NaN }, 'choose who played White'],
		['an unknown Black', { blackId: 99 }, 'choose who played Black'],
		['no result', { result: '' }, 'choose the result'],
		['an unknown result', { result: 'lost' }, 'choose the result'],
		['no date', { date: '' }, 'enter the date'],
		['an impossible date', { date: '2026-02-30' }, 'enter the date'],
		['a date in the future', { date: '2026-12-24' }, 'in the future'],
		['a date before the latest game', { date: '2026-12-09' }, 'latest game was on 10 Dec 2026']
	])('refuses %s', async (_, wrong, message) => {
		const db = await createClub();
		await enterGame(db, { ...input, date: '2026-12-10' }, TODAY);
		const before = await readEverything(db);
		expect(await enterGame(db, { ...input, ...wrong }, TODAY)).toMatchObject({
			ok: false,
			message: expect.stringContaining(message) as string
		});
		expect(await readEverything(db)).toEqual(before);
	});

	it('accepts the day of the latest game', async () => {
		const db = await createClub();
		await enterGame(db, { ...input, date: '2026-12-10' }, TODAY);
		expect(await enterGame(db, { ...input, date: '2026-12-10' }, TODAY)).toMatchObject({
			ok: true
		});
	});
});

describe('deleteLatestGame', () => {
	it('makes everything as it was before the game, one game after the other', async () => {
		const db = await createClub();
		const without = await readEverything(db);
		await enterGame(db, { ...input, date: '2026-12-10' }, TODAY);
		const withOne = await readEverything(db);
		await enterGame(db, { ...input, whiteId: BOB, blackId: GUEST }, TODAY);

		expect(await deleteLatestGame(db, 2)).toMatchObject({ ok: true });
		expect(await readEverything(db)).toEqual(withOne);
		expect(await deleteLatestGame(db, 1)).toMatchObject({ ok: true });
		expect(await readEverything(db)).toEqual(without);
	});

	it('refuses an older game', async () => {
		const db = await createClub();
		await enterGame(db, input, TODAY);
		await enterGame(db, input, TODAY);
		expect(await deleteLatestGame(db, 1)).toMatchObject({ ok: false });
		expect(await readGames(db)).toHaveLength(2);
	});

	it('does not delete a new game in place of one that is gone already', async () => {
		const db = await createClub();
		await enterGame(db, input, TODAY);
		await deleteLatestGame(db, 1);
		await enterGame(db, input, TODAY);
		expect(await deleteLatestGame(db, 1)).toMatchObject({ ok: false });
		expect(await readGames(db)).toHaveLength(1);
	});

	it('refuses when there is no game', async () => {
		expect(await deleteLatestGame(await createClub(), 1)).toMatchObject({ ok: false });
	});
});

it('keeps rating and games of a guest who becomes a member, who is then in the ranking', async () => {
	const db = await createClub();
	await enterGame(db, { ...input, whiteId: GUEST }, TODAY);
	const before = await readEverything(db);
	expect(before.ranking.map(({ name }) => name)).toEqual(['Bob']);

	await makeMember(db, GUEST);
	const after = await readEverything(db);
	expect(after.ranking[0]).toEqual({ place: 1, id: GUEST, name: 'Gus', rating: 1210 });
	expect(after.ratings).toEqual(before.ratings);
	expect(after.games).toEqual(before.games);
});
