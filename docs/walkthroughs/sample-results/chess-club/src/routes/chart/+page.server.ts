import { localDay } from '#lib/day.ts';
import { playerLabel } from '#lib/player-label.ts';
import { ratingsByDay } from '#lib/rating.ts';
import { db } from '#lib/server/db/index.ts';
import { readGames } from '#lib/server/games.ts';
import { readPlayers } from '#lib/server/players.ts';
import type { PageServerLoad } from './$types';

export const load: PageServerLoad = async ({ url }) => {
	const [players, games] = await Promise.all([readPlayers(db), readGames(db)]);
	const chosenIds = new Set(url.searchParams.getAll('player'));
	const chosen = players.filter(({ id }) => chosenIds.has(String(id)));
	const ratings = ratingsByDay(games);
	const today = localDay(new Date());
	return {
		players: players.map((player) => ({ id: player.id, label: playerLabel(player) })),
		chosenIds: chosen.map(({ id }) => id),
		lines: chosen.flatMap(({ id, name }) => {
			const days = ratings.get(id);
			return days ? [{ playerId: id, name, days }] : [];
		}),
		withoutGame: chosen.filter(({ id }) => !ratings.has(id)).map(({ name }) => name),
		firstDay: games[0]?.date ?? today,
		today
	};
};
