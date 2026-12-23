import { fail } from '@sveltejs/kit';
import { localDay } from '#lib/day.ts';
import { playerLabel } from '#lib/player-label.ts';
import { ranking } from '#lib/ranking.ts';
import { currentRatings } from '#lib/rating.ts';
import { db } from '#lib/server/db/index.ts';
import { fieldText } from '#lib/server/form.ts';
import { deleteLatestGame, enterGame, readGames } from '#lib/server/games.ts';
import { readPlayers } from '#lib/server/players.ts';
import type { Actions, PageServerLoad } from './$types';

export const load: PageServerLoad = async () => {
	const [players, games] = await Promise.all([readPlayers(db), readGames(db)]);
	const names = new Map(players.map(({ id, name }) => [id, name]));
	const latest = games.at(-1);
	return {
		ranking: ranking(players, currentRatings(games)),
		players: players.map((player) => ({ id: player.id, label: playerLabel(player) })),
		latestGame: latest && {
			id: latest.id,
			date: latest.date,
			white: names.get(latest.whiteId) ?? '',
			black: names.get(latest.blackId) ?? '',
			result: latest.result
		},
		today: localDay(new Date())
	};
};

export const actions: Actions = {
	enterGame: async ({ request }) => {
		const data = await request.formData();
		const typed = {
			whiteId: fieldText(data, 'whiteId'),
			blackId: fieldText(data, 'blackId'),
			result: fieldText(data, 'result'),
			date: fieldText(data, 'date')
		};
		const entered = await enterGame(
			db,
			{ ...typed, whiteId: Number(typed.whiteId), blackId: Number(typed.blackId) },
			localDay(new Date())
		);
		if (!entered.ok) return fail(400, { typed, enterMessage: entered.message });
		return { entered: entered.value };
	},

	deleteLatestGame: async ({ request }) => {
		const data = await request.formData();
		const deleted = await deleteLatestGame(db, Number(fieldText(data, 'gameId')));
		if (!deleted.ok) return fail(409, { deleteMessage: deleted.message });
		return { deleted: true };
	}
};
