export const START_RATING = 1200;

/** How much one game can change a rating: the usual value for chess players. */
const FACTOR = 20;

export const RESULTS = ['white_wins', 'black_wins', 'draw'] as const;
export type Result = (typeof RESULTS)[number];

export const RESULT_LABELS: Record<Result, string> = {
	white_wins: 'White wins',
	black_wins: 'Black wins',
	draw: 'Draw'
};

const POINTS_OF_WHITE: Record<Result, number> = { white_wins: 1, black_wins: 0, draw: 0.5 };

/** The rating change of White after a game. The one of Black is the opposite. */
export function whiteRatingChange(
	whiteRating: number,
	blackRating: number,
	result: Result
): number {
	const expectedPoints = 1 / (1 + 10 ** ((blackRating - whiteRating) / 400));
	// "+ 0" turns a -0 into a 0
	return Math.round(FACTOR * (POINTS_OF_WHITE[result] - expectedPoints)) + 0;
}

export interface RatedGame {
	date: string;
	whiteId: number;
	blackId: number;
	whiteRatingChange: number;
}

export interface DayRating {
	date: string;
	rating: number;
}

/**
 * For each player who has played: the rating after the last game of each day on which they played.
 * The games must be in the order in which they were entered.
 */
export function ratingsByDay(games: readonly RatedGame[]): Map<number, DayRating[]> {
	const ratings = new Map<number, DayRating[]>();

	function change(playerId: number, date: string, ratingChange: number) {
		const days = ratings.get(playerId) ?? [];
		ratings.set(playerId, days);
		const last = days.at(-1);
		const rating = (last?.rating ?? START_RATING) + ratingChange;
		if (last?.date === date) last.rating = rating;
		else days.push({ date, rating });
	}

	for (const game of games) {
		change(game.whiteId, game.date, game.whiteRatingChange);
		change(game.blackId, game.date, -game.whiteRatingChange);
	}
	return ratings;
}

/** The current rating of each player who has played. */
export function currentRatings(games: readonly RatedGame[]): Map<number, number> {
	const ratings = new Map<number, number>();
	for (const [playerId, days] of ratingsByDay(games)) {
		ratings.set(playerId, days.at(-1)?.rating ?? START_RATING);
	}
	return ratings;
}

/** The rating change as the user reads it, always with a sign: "+7", "−7" or "±0". */
export function formatRatingChange(change: number): string {
	if (change === 0) return '±0';
	return change > 0 ? `+${change}` : `−${-change}`;
}
