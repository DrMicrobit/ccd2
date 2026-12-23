import { describe, expect, it } from 'vitest';
import {
	currentRatings,
	formatRatingChange,
	ratingsByDay,
	whiteRatingChange,
	type RatedGame
} from './rating';

describe('whiteRatingChange', () => {
	// The example in the PRD: A has 1300, B has 1200
	it.each([
		['white_wins', 7],
		['draw', -3],
		['black_wins', -13]
	] as const)('White has 1300, Black 1200, %s: %i', (result, change) => {
		expect(whiteRatingChange(1300, 1200, result)).toBe(change);
	});

	it.each([
		['black_wins', -7],
		['draw', 3],
		['white_wins', 13]
	] as const)('is the same with the colours changed over, %s: %i', (result, change) => {
		expect(whiteRatingChange(1200, 1300, result)).toBe(change);
	});

	it.each([
		['white_wins', 10],
		['draw', 0],
		['black_wins', -10]
	] as const)('equal ratings, %s: %i', (result, change) => {
		expect(whiteRatingChange(1200, 1200, result)).toBe(change);
	});

	it('hardly changes when a much stronger player wins', () => {
		// Expected points: 1 / (1 + 10^-1) = 0.909. 20 × 0.091 = 1.8 and 20 × -0.909 = -18.2
		expect(whiteRatingChange(1600, 1200, 'white_wins')).toBe(2);
		expect(whiteRatingChange(1600, 1200, 'black_wins')).toBe(-18);
	});
});

const [ANNE, BOB, CARL] = [1, 2, 3];

const games: RatedGame[] = [
	{ date: '2026-12-03', whiteId: ANNE, blackId: BOB, whiteRatingChange: 10 },
	{ date: '2026-12-03', whiteId: BOB, blackId: ANNE, whiteRatingChange: 11 },
	{ date: '2026-12-10', whiteId: CARL, blackId: ANNE, whiteRatingChange: -10 }
];

describe('ratingsByDay', () => {
	it('has one value for each day on which the player played', () => {
		expect(ratingsByDay(games)).toEqual(
			new Map([
				[
					ANNE,
					[
						{ date: '2026-12-03', rating: 1199 },
						{ date: '2026-12-10', rating: 1209 }
					]
				],
				[BOB, [{ date: '2026-12-03', rating: 1201 }]],
				[CARL, [{ date: '2026-12-10', rating: 1190 }]]
			])
		);
	});

	it('is empty without games', () => {
		expect(ratingsByDay([])).toEqual(new Map());
	});
});

describe('currentRatings', () => {
	it('is the start rating plus all rating changes', () => {
		expect(currentRatings(games)).toEqual(
			new Map([
				[ANNE, 1209],
				[BOB, 1201],
				[CARL, 1190]
			])
		);
	});

	it('keeps the sum: what one player gains, the other one loses', () => {
		const sum = [...currentRatings(games).values()].reduce((a, b) => a + b, 0);
		expect(sum).toBe(3 * 1200);
	});
});

describe('formatRatingChange', () => {
	it.each([
		[7, '+7'],
		[-13, '−13'],
		[0, '±0']
	])('%i is "%s"', (change, text) => {
		expect(formatRatingChange(change)).toBe(text);
	});
});
