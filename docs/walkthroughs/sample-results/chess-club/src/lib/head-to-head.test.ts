import { describe, expect, it } from 'vitest';
import { formatHeadToHead, headToHeadRows, shareOfPoints } from './head-to-head';
import type { Result } from './rating';

const [BEN, CARLA, GUS, NORA] = [1, 2, 3, 4];
const PLAYERS = [
	{ id: BEN, name: 'Ben', isMember: true },
	{ id: CARLA, name: 'Carla', isMember: true },
	{ id: GUS, name: 'Gus', isMember: false },
	{ id: NORA, name: 'Nora', isMember: true }
];

const game = (whiteId: number, blackId: number, result: Result, whiteRatingChange = 0) => ({
	date: '2026-12-17',
	whiteId,
	blackId,
	result,
	whiteRatingChange
});

/** The example in the PRD: Ben won 1, 1 was a draw, Carla won 4. Both play White and Black. */
const EXAMPLE = [
	game(BEN, CARLA, 'white_wins', 10),
	game(CARLA, BEN, 'draw', 1),
	game(BEN, CARLA, 'black_wins', -10),
	game(BEN, CARLA, 'black_wins', -10),
	game(CARLA, BEN, 'white_wins', 9),
	game(CARLA, BEN, 'white_wins', 9)
];

describe('headToHeadRows', () => {
	it('has the two cells of the example in the PRD', () => {
		// Carla has the better rating now, so she is first
		expect(headToHeadRows(PLAYERS, EXAMPLE)).toEqual([
			{ player: PLAYERS[1], cells: [undefined, { wins: 4, draws: 1, losses: 1 }] },
			{ player: PLAYERS[0], cells: [{ wins: 1, draws: 1, losses: 4 }, undefined] }
		]);
	});

	it('has guests who have played, but no player without a game', () => {
		const rows = headToHeadRows(PLAYERS, [...EXAMPLE, game(GUS, BEN, 'draw')]);
		expect(rows.map(({ player }) => player.name)).toEqual(['Carla', 'Gus', 'Ben']);
		// Carla and Gus have never played against each other
		expect(rows.map(({ cells }) => cells.map((cell) => cell && formatHeadToHead(cell)))).toEqual([
			[undefined, undefined, '4–1–1'],
			[undefined, undefined, '0–1–0'],
			['1–1–4', '0–1–0', undefined]
		]);
	});

	it('sorts players with equal ratings by name', () => {
		const players = [...PLAYERS].reverse();
		const rows = headToHeadRows(players, [game(CARLA, BEN, 'draw')]);
		expect(rows.map(({ player }) => player.name)).toEqual(['Ben', 'Carla']);
	});

	it('is empty without a game', () => {
		expect(headToHeadRows(PLAYERS, [])).toEqual([]);
	});
});

describe('shareOfPoints', () => {
	it.each([
		[1, 1, 4, 0.25],
		[4, 1, 1, 0.75],
		[1, 0, 0, 1],
		[0, 0, 6, 0],
		[0, 3, 0, 0.5],
		[2, 0, 2, 0.5]
	])('of %i wins, %i draws and %i losses is %f', (wins, draws, losses, share) => {
		expect(shareOfPoints({ wins, draws, losses })).toBe(share);
	});
});
