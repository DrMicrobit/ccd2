import { describe, expect, it } from 'vitest';
import { dayFromNumber, dayNumber, formatDay, isDay, localDay } from './day';

describe('localDay', () => {
	it('is the day on the wall clock, also just after midnight and just before', () => {
		expect(localDay(new Date(2026, 0, 5, 0, 1))).toBe('2026-01-05');
		expect(localDay(new Date(2026, 11, 23, 23, 59))).toBe('2026-12-23');
	});
});

describe('isDay', () => {
	it.each(['2026-12-23', '2028-02-29'])('accepts %s', (text) => {
		expect(isDay(text)).toBe(true);
	});

	it.each(['', '2026-02-30', '2027-02-29', '2026-13-01', '23.12.2026', '2026-1-5', 'today'])(
		'refuses "%s"',
		(text) => {
			expect(isDay(text)).toBe(false);
		}
	);
});

describe('day numbers', () => {
	it('count the days since 1970-01-01', () => {
		expect(dayNumber('1970-01-01')).toBe(0);
		expect(dayNumber('1971-01-01')).toBe(365);
	});

	it('differ by the days in between, also over a change of the clock', () => {
		expect(dayNumber('2026-04-02') - dayNumber('2026-03-26')).toBe(7);
	});

	it('can be turned back into the day', () => {
		expect(dayFromNumber(dayNumber('2026-12-23'))).toBe('2026-12-23');
	});
});

describe('formatDay', () => {
	it('is easy to read', () => {
		expect(formatDay('2026-12-03')).toBe('3 Dec 2026');
	});
});
