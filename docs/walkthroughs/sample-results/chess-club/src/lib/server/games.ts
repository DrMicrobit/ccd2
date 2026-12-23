import { asc, desc, eq } from 'drizzle-orm';
import { formatDay, isDay } from '../day';
import { currentRatings, RESULTS, START_RATING, whiteRatingChange, type Result } from '../rating';
import type { Database } from './db/open';
import { game } from './db/schema';
import { refused, type Outcome } from './outcome';
import { readPlayers } from './players';

export type Game = typeof game.$inferSelect;

/** All games in the order in which they were entered: the last one is the latest game. */
export async function readGames(db: Pick<Database, 'select'>): Promise<Game[]> {
	return db.select().from(game).orderBy(asc(game.id));
}

export interface NewRating {
	name: string;
	rating: number;
	ratingChange: number;
}

function isResult(text: string): text is Result {
	return RESULTS.some((result) => result === text);
}

/** Enters a game and returns the new ratings of both players. */
export async function enterGame(
	db: Database,
	input: { whiteId: number; blackId: number; result: string; date: string },
	today: string
): Promise<Outcome<{ white: NewRating; black: NewRating }>> {
	const { whiteId, blackId, result, date } = input;

	return db.transaction(async (tx) => {
		const players = await readPlayers(tx);
		const white = players.find(({ id }) => id === whiteId);
		const black = players.find(({ id }) => id === blackId);
		if (!white) return refused('Please choose who played White.');
		if (!black) return refused('Please choose who played Black.');
		if (white === black) {
			return refused(
				`${white.name} cannot play against themselves. Please choose two different players.`
			);
		}
		if (!isResult(result)) return refused('Please choose the result.');
		if (!isDay(date)) return refused('Please enter the date of the game.');
		if (date > today) {
			return refused('The date is in the future. Please enter today or an earlier day.');
		}

		const games = await readGames(tx);
		const latest = games.at(-1);
		if (latest && date < latest.date) {
			return refused(
				`The latest game was on ${formatDay(latest.date)}. Please enter that day or a later one.`
			);
		}

		const ratings = currentRatings(games);
		const whiteRating = ratings.get(whiteId) ?? START_RATING;
		const blackRating = ratings.get(blackId) ?? START_RATING;
		const change = whiteRatingChange(whiteRating, blackRating, result);
		await tx.insert(game).values({ date, whiteId, blackId, result, whiteRatingChange: change });

		return {
			ok: true,
			value: {
				white: { name: white.name, rating: whiteRating + change, ratingChange: change },
				// "0 -" and not "-", which would make a -0 of a 0
				black: { name: black.name, rating: blackRating - change, ratingChange: 0 - change }
			}
		};
	});
}

/** Deletes a game, but only if it is the latest one. */
export async function deleteLatestGame(db: Database, gameId: number): Promise<Outcome<Game>> {
	return db.transaction(async (tx) => {
		const [latest] = await tx.select().from(game).orderBy(desc(game.id)).limit(1);
		if (latest?.id !== gameId) {
			return refused(
				'This is not the latest game any more, so it was not deleted. Please check the latest game below.'
			);
		}
		await tx.delete(game).where(eq(game.id, gameId));
		return { ok: true, value: latest };
	});
}
