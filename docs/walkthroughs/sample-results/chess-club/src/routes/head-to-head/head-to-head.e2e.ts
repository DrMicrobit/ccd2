import { expect, test, type Page } from '@playwright/test';
import { addPlayer, enterGame, open, urlOf, watchErrors } from '../../e2e-helpers';

test.use({ baseURL: urlOf('headToHead') });

/** The cell in the row of one player and the column of another one */
async function cell(page: Page, player: string, opponent: string) {
	const names = await page.getByRole('columnheader').allTextContents();
	expect(names).toContain(opponent);
	return page
		.getByRole('row')
		.filter({ has: page.getByRole('rowheader', { name: player, exact: true }) })
		.locator('td')
		.nth(names.indexOf(opponent));
}

const colour = async (page: Page, player: string, opponent: string) =>
	(await cell(page, player, opponent)).evaluate((td) => getComputedStyle(td).backgroundColor);

async function enterGames(page: Page, games: [white: string, black: string, result: string][]) {
	await open(page, '/');
	for (const [white, black, result] of games) {
		await enterGame(page, white, black, result);
		await expect(page.getByLabel('White', { exact: true })).toHaveValue('');
	}
}

test('says so when nobody has played', async ({ page }) => {
	const errors = watchErrors(page);
	await page.goto(`${urlOf('empty')}/head-to-head`);
	await expect(page.getByRole('heading', { level: 1 })).toHaveText('Head-to-head');
	await expect(page.getByText('Nobody has played yet.')).toBeVisible();
	await expect(page.getByRole('table')).toBeHidden();
	expect(errors).toEqual([]);
});

test('shows the example data', async ({ page }) => {
	const errors = watchErrors(page);
	await page.goto(`${urlOf('example')}/head-to-head`);
	// 8 members and 2 guests, but not Nora Newcomer, who has not played
	await expect(page.getByRole('rowheader')).toHaveCount(10);
	await expect(page.getByRole('rowheader', { name: 'Gus Gambit (guest)' })).toBeVisible();
	await page.screenshot({ path: 'test-results/head-to-head.png', fullPage: true });
	expect(errors).toEqual([]);
});

test('follows the games that are entered and deleted', async ({ page }) => {
	const errors = watchErrors(page);
	await addPlayer(page, 'Ben', 'Member');
	await addPlayer(page, 'Carla', 'Member');
	await addPlayer(page, 'Gus', 'Guest');
	await addPlayer(page, 'Nora', 'Member');
	// The example in the PRD
	await enterGames(page, [
		['Ben', 'Carla', 'White wins'],
		['Carla', 'Ben', 'Draw'],
		['Ben', 'Carla', 'Black wins'],
		['Ben', 'Carla', 'Black wins'],
		['Carla', 'Ben', 'White wins'],
		['Carla', 'Ben', 'White wins'],
		['Gus (guest)', 'Ben', 'Draw']
	]);

	await page.getByRole('link', { name: 'Head-to-head' }).click();
	await expect(page.getByRole('rowheader')).toHaveText(['Carla', 'Gus (guest)', 'Ben']);
	await expect(await cell(page, 'Ben', 'Carla')).toHaveText('1–1–4');
	await expect(await cell(page, 'Carla', 'Ben')).toHaveText('4–1–1');
	await expect(await cell(page, 'Ben', 'Gus (guest)')).toHaveText('0–1–0');
	await expect(await cell(page, 'Carla', 'Gus (guest)')).toHaveText('');
	await expect(await cell(page, 'Ben', 'Ben')).toHaveText('');

	// Weak, strong, equal and never played all look different
	const colours = [
		await colour(page, 'Ben', 'Carla'),
		await colour(page, 'Carla', 'Ben'),
		await colour(page, 'Ben', 'Gus (guest)'),
		await colour(page, 'Carla', 'Gus (guest)')
	];
	expect(new Set(colours).size).toBe(4);
	expect(await colour(page, 'Ben', 'Ben')).toBe(colours[3]);

	await open(page, '/');
	page.once('dialog', (dialog) => void dialog.accept());
	await page.getByRole('button', { name: 'Delete latest game' }).click();
	await expect(page.getByRole('status')).toContainText('The game was deleted.');
	await page.getByRole('link', { name: 'Head-to-head' }).click();
	await expect(page.getByRole('rowheader')).toHaveText(['Carla', 'Ben']);
	expect(errors).toEqual([]);
});

test('keeps the names in sight with 15 players', async ({ page }) => {
	// Runs after the test above, in the same database: Ben and Carla are there already
	const long = 'Maximiliana-Alexandra von Hohenstein-Berg'.slice(0, 40);
	const names = [...Array.from({ length: 12 }, (_, i) => `Player Number ${i + 1}`), long];
	for (const name of names) await addPlayer(page, name, 'Member');
	await enterGames(
		page,
		names.map((name) => [name, 'Ben', 'White wins'])
	);

	await page.getByRole('link', { name: 'Head-to-head' }).click();
	await expect(page.getByRole('rowheader')).toHaveCount(15);
	await page.screenshot({ path: 'test-results/head-to-head-15.png', fullPage: true });

	// Also in a small window, scrolled to the last cell
	await page.setViewportSize({ width: 800, height: 500 });
	const last = page.locator('tbody tr').last().locator('td').last();
	await last.scrollIntoViewIfNeeded();
	// Not 1: the browser rounds to whole pixels
	await expect(last).toBeInViewport({ ratio: 0.95 });
	await expect(page.getByRole('rowheader').last()).toBeInViewport({ ratio: 0.95 });
	await expect(page.getByRole('columnheader').last()).toBeInViewport({ ratio: 0.95 });
	// The names are not squeezed: "Ben" is on one line
	const ben = await page.getByRole('rowheader', { name: 'Ben', exact: true }).boundingBox();
	expect(ben?.height).toBeLessThan(50);
	await page.screenshot({ path: 'test-results/head-to-head-small.png' });
	expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(
		true
	);
});
