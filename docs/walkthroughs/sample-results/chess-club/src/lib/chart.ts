import type { DayRating } from './rating';

/** The line of one player in the chart. */
export interface PlayerLine {
	playerId: number;
	name: string;
	days: DayRating[];
}

// In this order neighbours are easy to tell apart, also for people who see colours differently
const COLOURS = [
	'#257de0', // blue
	'#f47230', // orange
	'#00b894', // aqua
	'#f2a600', // yellow
	'#ee7fac', // magenta
	'#008a17', // green
	'#6a4ce2', // violet
	'#ec4647' // red
];
const DOTS = ['circle', 'triangle', 'rect', 'rectRot'] as const;
const DASHES = [[], [8, 4], [2, 4], [12, 4, 2, 4]];

export interface LineLook {
	colour: string;
	dot: (typeof DOTS)[number];
	dash: number[];
}

/** The item at this position, and the first one again after the last one. */
function pick<T>(items: readonly T[], position: number): T {
	return items[position % items.length] as T;
}

/**
 * How the line of a player looks. It depends only on the player, so it stays the same whoever else
 * is chosen. The colours repeat after 8 players, but then with other dots and dashes: all of
 * 32 players in a row look different.
 */
export function lineLook(playerId: number): LineLook {
	const position = playerId - 1;
	const round = Math.floor(position / COLOURS.length);
	return {
		colour: pick(COLOURS, position),
		dot: pick(DOTS, position + round),
		dash: pick(DASHES, round)
	};
}

const MAX_DATE_TICKS = 8;

/**
 * The days that are written on the date axis, as day numbers: from the first game on in steps of
 * whole weeks, because the club plays once a week. If all is within a week, every day.
 */
export function dateTicks(first: number, last: number): number[] {
	const days = last - first;
	const step = days < 7 ? 1 : 7 * Math.ceil(days / 7 / (MAX_DATE_TICKS - 1));
	const ticks: number[] = [];
	for (let tick = first; tick <= last; tick += step) ticks.push(tick);
	return ticks;
}

export interface TableRow {
	date: string;
	/** In the order of the lines. Undefined: the player did not play on this day. */
	ratings: (number | undefined)[];
}

/** The values of the chart as a table, one row for each day on which anybody played, newest first. */
export function tableRows(lines: readonly PlayerLine[]): TableRow[] {
	const dates = new Set(lines.flatMap(({ days }) => days.map(({ date }) => date)));
	return [...dates]
		.sort()
		.reverse()
		.map((date) => ({
			date,
			ratings: lines.map(({ days }) => days.find((day) => day.date === date)?.rating)
		}));
}
