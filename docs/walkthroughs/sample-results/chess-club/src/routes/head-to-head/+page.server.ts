import { formatHeadToHead, headToHeadRows, shareOfPoints } from '#lib/head-to-head.ts';
import { playerLabel } from '#lib/player-label.ts';
import { db } from '#lib/server/db/index.ts';
import { readGames } from '#lib/server/games.ts';
import { readPlayers } from '#lib/server/players.ts';
import type { PageServerLoad } from './$types';

export const load: PageServerLoad = async () => {
	const [players, games] = await Promise.all([readPlayers(db), readGames(db)]);
	return {
		rows: headToHeadRows(players, games).map(({ player, cells }) => ({
			id: player.id,
			label: playerLabel(player),
			cells: cells.map(
				(cell) => cell && { text: formatHeadToHead(cell), share: shareOfPoints(cell) }
			)
		}))
	};
};
