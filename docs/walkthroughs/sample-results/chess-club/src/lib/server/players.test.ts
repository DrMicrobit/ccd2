import { describe, expect, it } from 'vitest';
import { addPlayer, makeMember, readPlayers } from './players';
import { createTestDatabase } from './test-database';

describe('addPlayer', () => {
	it('adds members and guests', async () => {
		const db = await createTestDatabase();
		await addPlayer(db, { name: 'Bob', isMember: false });
		await addPlayer(db, { name: 'Anne', isMember: true });
		expect(await readPlayers(db)).toEqual([
			{ id: 2, name: 'Anne', isMember: true },
			{ id: 1, name: 'Bob', isMember: false }
		]);
	});

	it('removes needless spaces', async () => {
		const db = await createTestDatabase();
		const added = await addPlayer(db, { name: '  Anne   Marie ', isMember: true });
		expect(added).toMatchObject({ ok: true, value: { name: 'Anne Marie' } });
	});

	it.each([
		['', 'Please enter a name.'],
		['   ', 'Please enter a name.'],
		['x'.repeat(41), 'Please enter a name with at most 40 characters.']
	])('refuses the name "%s"', async (name, message) => {
		const db = await createTestDatabase();
		expect(await addPlayer(db, { name, isMember: true })).toEqual({ ok: false, message });
		expect(await readPlayers(db)).toEqual([]);
	});

	it('refuses a name that is taken, whatever its upper and lower case', async () => {
		const db = await createTestDatabase();
		await addPlayer(db, { name: 'Änne', isMember: true });
		const again = await addPlayer(db, { name: 'äNNE', isMember: false });
		expect(again).toMatchObject({
			ok: false,
			message: expect.stringContaining('already a player called Änne') as string
		});
		expect(await readPlayers(db)).toHaveLength(1);
	});
});

describe('makeMember', () => {
	it('makes a guest a member', async () => {
		const db = await createTestDatabase();
		await addPlayer(db, { name: 'Bob', isMember: false });
		await makeMember(db, 1);
		expect(await readPlayers(db)).toEqual([{ id: 1, name: 'Bob', isMember: true }]);
	});

	it.each([99, NaN])('refuses the unknown player %d', async (id) => {
		const db = await createTestDatabase();
		expect(await makeMember(db, id)).toMatchObject({ ok: false });
	});
});
