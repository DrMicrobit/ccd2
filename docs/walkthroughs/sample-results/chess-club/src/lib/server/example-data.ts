import { dayFromNumber, dayNumber } from '../day';
import type { Result } from '../rating';
import type { Database } from './db/open';
import { enterGame } from './games';
import { addPlayer, readPlayers } from './players';

const EVENINGS = 12;

/** All names are invented. The skill decides how often a player wins; it is not the rating. */
const PLAYERS = [
	{ name: 'Quinn Queensley', isMember: true, skill: 9 },
	{ name: 'Rob Rook', isMember: true, skill: 8 },
	{ name: 'Bella Bishop', isMember: true, skill: 7 },
	{ name: 'Kit Knightley', isMember: true, skill: 6 },
	{ name: 'Cleo Castling', isMember: true, skill: 5 },
	{ name: 'Eddie Endgame', isMember: true, skill: 4 },
	{ name: 'Oona Opening', isMember: true, skill: 3 },
	{ name: 'Paul Pawnson', isMember: true, skill: 2 },
	{ name: 'Gus Gambit', isMember: false, skill: 7 },
	{ name: 'Stella Stalemate', isMember: false, skill: 4 }
];
const PLAYER_WITHOUT_GAME = { name: 'Nora Newcomer', isMember: true };

/** Random numbers from 0 to 1 that are the same each time. */
function createRandom(seed: number): () => number {
	let state = seed;
	return () => {
		state = (state * 1664525 + 1013904223) % 2 ** 32;
		return state / 2 ** 32;
	};
}

interface ExampleGame {
	date: string;
	white: string;
	black: string;
	result: Result;
}

/** Games on the last 12 Thursdays, today included if it is one. */
export function exampleGames(today: string): ExampleGame[] {
	const random = createRandom(7);
	const lastDay = dayNumber(today);
	// Day 0, 1970-01-01, was a Thursday
	const lastThursday = lastDay - (lastDay % 7);
	const games: ExampleGame[] = [];

	for (let evening = EVENINGS - 1; evening >= 0; evening--) {
		const date = dayFromNumber(lastThursday - 7 * evening);
		// Members come nearly every time, guests now and then
		const present = PLAYERS.filter(({ isMember }) => random() < (isMember ? 0.8 : 0.35));
		for (let round = 0; round < 2; round++) {
			const waiting = present
				.map((player) => ({ player, order: random() }))
				.sort((a, b) => a.order - b.order)
				.map(({ player }) => player);
			while (waiting.length >= 2) {
				const [white, black] = waiting.splice(0, 2);
				if (!white || !black) break;
				const chanceOfWhite = 0.5 + (white.skill - black.skill) * 0.08;
				const luck = random();
				const result =
					Math.abs(luck - chanceOfWhite) < 0.1
						? 'draw'
						: luck < chanceOfWhite
							? 'white_wins'
							: 'black_wins';
				games.push({ date, white: white.name, black: black.name, result });
			}
		}
	}
	return games;
}

/**
 * Fills an empty database with invented players and games. A database that has players already
 * stays as it is.
 */
export async function fillWithExampleData(db: Database, today: string): Promise<void> {
	if ((await readPlayers(db)).length > 0) return;

	const ids = new Map<string, number>();
	for (const { name, isMember } of [...PLAYERS, PLAYER_WITHOUT_GAME]) {
		const added = await addPlayer(db, { name, isMember });
		if (!added.ok) throw new Error(added.message);
		ids.set(name, added.value.id);
	}
	for (const { date, white, black, result } of exampleGames(today)) {
		const entered = await enterGame(
			db,
			{ date, result, whiteId: ids.get(white) ?? NaN, blackId: ids.get(black) ?? NaN },
			today
		);
		if (!entered.ok) throw new Error(entered.message);
	}
}
