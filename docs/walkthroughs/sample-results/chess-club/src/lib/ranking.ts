export interface RankedMember {
	place: number;
	id: number;
	name: string;
	rating: number;
}

/**
 * All members who have played, best first. Members with equal ratings share a place, and the
 * places after them are left out: 1, 2, 2, 4.
 *
 * @param ratings the current ratings of the players who have played
 */
export function ranking(
	players: readonly { id: number; name: string; isMember: boolean }[],
	ratings: ReadonlyMap<number, number>
): RankedMember[] {
	const members: Omit<RankedMember, 'place'>[] = [];
	for (const { id, name, isMember } of players) {
		const rating = ratings.get(id);
		if (isMember && rating !== undefined) members.push({ id, name, rating });
	}
	members.sort((a, b) => b.rating - a.rating || a.name.localeCompare(b.name));

	return members.map((member) => ({
		place: members.findIndex((other) => other.rating === member.rating) + 1,
		...member
	}));
}
