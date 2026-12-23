CREATE TABLE `game` (
	`id` integer PRIMARY KEY AUTOINCREMENT NOT NULL,
	`date` text NOT NULL,
	`white_id` integer NOT NULL,
	`black_id` integer NOT NULL,
	`result` text NOT NULL,
	`white_rating_change` integer NOT NULL,
	FOREIGN KEY (`white_id`) REFERENCES `player`(`id`) ON UPDATE no action ON DELETE no action,
	FOREIGN KEY (`black_id`) REFERENCES `player`(`id`) ON UPDATE no action ON DELETE no action,
	CONSTRAINT "game_two_players" CHECK("game"."white_id" <> "game"."black_id"),
	CONSTRAINT "game_result" CHECK("game"."result" in ('white_wins', 'black_wins', 'draw'))
);
--> statement-breakpoint
CREATE TABLE `player` (
	`id` integer PRIMARY KEY AUTOINCREMENT NOT NULL,
	`name` text NOT NULL,
	`is_member` integer NOT NULL,
	CONSTRAINT "player_name_not_empty" CHECK(trim("player"."name") <> '')
);
--> statement-breakpoint
CREATE UNIQUE INDEX `player_name_unique` ON `player` (lower("name"));