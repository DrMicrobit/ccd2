// A day is a text like "2026-12-23", so that days can be compared as they are.

const MILLISECONDS_PER_DAY = 24 * 60 * 60 * 1000;

/** The day that the clock on the wall shows, not the day in UTC. */
export function localDay(time: Date): string {
	const year = String(time.getFullYear()).padStart(4, '0');
	const month = String(time.getMonth() + 1).padStart(2, '0');
	const day = String(time.getDate()).padStart(2, '0');
	return `${year}-${month}-${day}`;
}

/** Whether the text is a day that exists: "2026-02-30" is not. */
export function isDay(text: string): boolean {
	if (!/^\d{4}-\d{2}-\d{2}$/.test(text)) return false;
	const time = new Date(`${text}T00:00:00Z`);
	return !Number.isNaN(time.getTime()) && time.toISOString().startsWith(text);
}

/** Days since 1970-01-01, for the date axis of a chart. */
export function dayNumber(day: string): number {
	return Date.parse(`${day}T00:00:00Z`) / MILLISECONDS_PER_DAY;
}

export function dayFromNumber(number: number): string {
	return new Date(number * MILLISECONDS_PER_DAY).toISOString().slice(0, 10);
}

const dayFormat = new Intl.DateTimeFormat('en-GB', {
	day: 'numeric',
	month: 'short',
	year: 'numeric',
	timeZone: 'UTC'
});

/** The day as the user reads it: "23 Dec 2026". */
export function formatDay(day: string): string {
	return dayFormat.format(new Date(`${day}T00:00:00Z`));
}
