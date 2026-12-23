import { fail } from '@sveltejs/kit';
import { currentRatings, START_RATING } from '#lib/rating.ts';
import { db } from '#lib/server/db/index.ts';
import { fieldText } from '#lib/server/form.ts';
import { readGames } from '#lib/server/games.ts';
import { addPlayer, makeMember, readPlayers } from '#lib/server/players.ts';
import type { Actions, PageServerLoad } from './$types';

export const load: PageServerLoad = async () => {
	const [players, games] = await Promise.all([readPlayers(db), readGames(db)]);
	const ratings = currentRatings(games);
	return {
		players: players.map((player) => ({
			...player,
			rating: ratings.get(player.id) ?? START_RATING
		}))
	};
};

export const actions: Actions = {
	addPlayer: async ({ request }) => {
		const data = await request.formData();
		const name = fieldText(data, 'name');
		const kind = fieldText(data, 'kind');
		if (kind !== 'member' && kind !== 'guest') {
			return fail(400, { name, kind, addMessage: 'Please choose member or guest.' });
		}

		const added = await addPlayer(db, { name, isMember: kind === 'member' });
		if (!added.ok) return fail(400, { name, kind, addMessage: added.message });
		return { added: `${added.value.name} was added as a ${kind}.` };
	},

	makeMember: async ({ request }) => {
		const data = await request.formData();
		const changed = await makeMember(db, Number(fieldText(data, 'playerId')));
		if (!changed.ok) return fail(400, { memberMessage: changed.message });
		return { changed: `${changed.value.name} is a member now.` };
	}
};
