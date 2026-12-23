import { describe, expect, it } from 'vitest';
import { dateTicks, lineLook, tableRows } from './chart';

describe('lineLook', () => {
	it('is different for each of 32 players', () => {
		const looks = Array.from({ length: 32 }, (_, i) => {
			const { colour, dot } = lineLook(i + 1);
			return `${colour} ${dot}`;
		});
		expect(new Set(looks).size).toBe(32);
	});

	it('has a full line for the first 8 players and dashes after them', () => {
		expect(lineLook(8).dash).toEqual([]);
		expect(lineLook(9).dash).toEqual([8, 4]);
	});
});

describe('dateTicks', () => {
	it('has every day if there are few', () => {
		expect(dateTicks(100, 100)).toEqual([100]);
		expect(dateTicks(100, 103)).toEqual([100, 101, 102, 103]);
	});

	it('has every week, on the weekday of the first game', () => {
		expect(dateTicks(100, 130)).toEqual([100, 107, 114, 121, 128]);
	});

	it.each([7, 49, 50, 365, 4000])('has 2 to 8 days for %i days', (days) => {
		const { length } = dateTicks(0, days);
		expect(length).toBeGreaterThanOrEqual(2);
		expect(length).toBeLessThanOrEqual(8);
	});
});

describe('tableRows', () => {
	it('puts the ratings of all lines on the same dates', () => {
		const anne = {
			playerId: 1,
			name: 'Anne',
			days: [
				{ date: '2026-12-03', rating: 1210 },
				{ date: '2026-12-10', rating: 1219 }
			]
		};
		const bob = { playerId: 2, name: 'Bob', days: [{ date: '2026-12-10', rating: 1181 }] };
		expect(tableRows([anne, bob])).toEqual([
			{ date: '2026-12-10', ratings: [1219, 1181] },
			{ date: '2026-12-03', ratings: [1210, undefined] }
		]);
	});
});
