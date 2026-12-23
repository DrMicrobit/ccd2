import { currentRatings, type RatedGame, type Result } from './rating';

/** How one player did in all games against one other player. */
export interface HeadToHead {
	wins: number;
	draws: number;
	losses: number;
}

export interface HeadToHeadRow<P> {
	player: P;
	/** In the order of the rows. Undefined: no game, or the player themselves. */
	cells: (HeadToHead | undefined)[];
}

const OUTCOME_FOR_WHITE = { white_wins: 'wins', draw: 'draws', black_wins: 'losses' } as const;
const OUTCOME_FOR_BLACK = { white_wins: 'losses', draw: 'draws', black_wins: 'wins' } as const;

/**
 * Everybody against everybody: one row for each player who has played, best rating first. The
 * columns are the same players in the same order.
 */
export function headToHeadRows<P extends { id: number; name: string }>(
	players: readonly P[],
	games: readonly (RatedGame & { result: Result })[]
): HeadToHeadRow<P>[] {
	const ratings = currentRatings(games);
	const ratingOf = ({ id }: P) => ratings.get(id) ?? 0;
	const active = players
		.filter(({ id }) => ratings.has(id))
		.sort((a, b) => ratingOf(b) - ratingOf(a) || a.name.localeCompare(b.name));

	const all = new Map<string, HeadToHead>();
	function count(playerId: number, opponentId: number, what: keyof HeadToHead) {
		const key = `${playerId}-${opponentId}`;
		const headToHead = all.get(key) ?? { wins: 0, draws: 0, losses: 0 };
		headToHead[what]++;
		all.set(key, headToHead);
	}
	for (const { whiteId, blackId, result } of games) {
		count(whiteId, blackId, OUTCOME_FOR_WHITE[result]);
		count(blackId, whiteId, OUTCOME_FOR_BLACK[result]);
	}

	return active.map((player) => ({
		player,
		cells: active.map((opponent) => all.get(`${player.id}-${opponent.id}`))
	}));
}

/** The share of points, from 0 to 1. A win is 1 point, a draw 0.5, a loss 0. */
export function shareOfPoints({ wins, draws, losses }: HeadToHead): number {
	return (wins + draws * 0.5) / (wins + draws + losses);
}

/** As the user reads it: "1–1–4" for 1 win, 1 draw and 4 losses. */
export function formatHeadToHead({ wins, draws, losses }: HeadToHead): string {
	return `${wins}–${draws}–${losses}`;
}
