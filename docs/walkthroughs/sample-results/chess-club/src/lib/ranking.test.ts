import { expect, it } from 'vitest';
import { ranking } from './ranking';

const member = (id: number, name: string) => ({ id, name, isMember: true });
const guest = (id: number, name: string) => ({ id, name, isMember: false });

it('sorts by rating, best first', () => {
	const players = [member(1, 'Anne'), member(2, 'Bob')];
	const ratings = new Map([
		[1, 1190],
		[2, 1210]
	]);
	expect(ranking(players, ratings)).toEqual([
		{ place: 1, id: 2, name: 'Bob', rating: 1210 },
		{ place: 2, id: 1, name: 'Anne', rating: 1190 }
	]);
});

it('gives members with equal ratings the same place and leaves out the next one', () => {
	const players = [member(1, 'Dora'), member(2, 'Carl'), member(3, 'Bob'), member(4, 'Anne')];
	const ratings = new Map([
		[1, 1190],
		[2, 1200],
		[3, 1200],
		[4, 1210]
	]);
	expect(ranking(players, ratings).map(({ place, name }) => [place, name])).toEqual([
		[1, 'Anne'],
		[2, 'Bob'],
		[2, 'Carl'],
		[4, 'Dora']
	]);
});

it('leaves out guests and members without a game', () => {
	const players = [member(1, 'Anne'), guest(2, 'Bob'), member(3, 'Carl')];
	const ratings = new Map([
		[1, 1190],
		[2, 1210]
	]);
	expect(ranking(players, ratings).map(({ name }) => name)).toEqual(['Anne']);
});
