import { sql } from 'drizzle-orm';
import { check, integer, sqliteTable, text, uniqueIndex } from 'drizzle-orm/sqlite-core';
import { RESULTS } from '../../rating';

export const player = sqliteTable(
	'player',
	{
		id: integer('id').primaryKey({ autoIncrement: true }),
		name: text('name').notNull(),
		isMember: integer('is_member', { mode: 'boolean' }).notNull()
	},
	(t) => [
		uniqueIndex('player_name_unique').on(sql`lower(${t.name})`),
		check('player_name_not_empty', sql`trim(${t.name}) <> ''`)
	]
);

export const game = sqliteTable(
	'game',
	{
		// AUTOINCREMENT never uses the id of a deleted game again, so an old browser tab cannot
		// delete a newer game. The latest game is the one with the highest id.
		id: integer('id').primaryKey({ autoIncrement: true }),
		date: text('date').notNull(),
		whiteId: integer('white_id')
			.notNull()
			.references(() => player.id),
		blackId: integer('black_id')
			.notNull()
			.references(() => player.id),
		result: text('result', { enum: RESULTS }).notNull(),
		// The rating change of Black is the opposite
		whiteRatingChange: integer('white_rating_change').notNull()
	},
	(t) => [
		check('game_two_players', sql`${t.whiteId} <> ${t.blackId}`),
		check('game_result', sql`${t.result} in ('white_wins', 'black_wins', 'draw')`)
	]
);
