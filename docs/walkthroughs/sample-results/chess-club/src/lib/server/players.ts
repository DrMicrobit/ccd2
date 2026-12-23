import { eq } from 'drizzle-orm';
import type { Database } from './db/open';
import { player } from './db/schema';
import { refused, type Outcome } from './outcome';

export const MAX_NAME_LENGTH = 40;

export type Player = typeof player.$inferSelect;

/** All players, sorted by name. */
export async function readPlayers(db: Pick<Database, 'select'>): Promise<Player[]> {
	const players = await db.select().from(player);
	return players.sort((a, b) => a.name.localeCompare(b.name));
}

export async function addPlayer(
	db: Database,
	input: { name: string; isMember: boolean }
): Promise<Outcome<Player>> {
	const name = input.name.trim().replace(/\s+/g, ' ');
	if (name === '') return refused('Please enter a name.');
	if (name.length > MAX_NAME_LENGTH) {
		return refused(`Please enter a name with at most ${MAX_NAME_LENGTH} characters.`);
	}

	return db.transaction(async (tx) => {
		// SQLite's lower() only knows the letters A to Z, so the index alone does not find "ÄNNE"
		const sameName = (await readPlayers(tx)).find(
			(other) => other.name.toLowerCase() === name.toLowerCase()
		);
		if (sameName) {
			return refused(
				`There is already a player called ${sameName.name}. Please enter another name, for example with the first letter of the last name.`
			);
		}
		const [added] = await tx.insert(player).values({ name, isMember: input.isMember }).returning();
		if (!added) throw new Error('The player was not added');
		return { ok: true, value: added };
	});
}

/** Makes a guest a member. The rating and the games stay as they are. */
export async function makeMember(db: Database, playerId: number): Promise<Outcome<Player>> {
	const unknown = 'This player does not exist. Please load the page again.';
	// The database driver does not take a NaN
	if (!Number.isInteger(playerId)) return refused(unknown);
	const [changed] = await db
		.update(player)
		.set({ isMember: true })
		.where(eq(player.id, playerId))
		.returning();
	return changed ? { ok: true, value: changed } : refused(unknown);
}
