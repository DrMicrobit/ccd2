import { expect, test, type Page } from '@playwright/test';
import { localDay } from '../lib/day';
import { addPlayer, enterGame, open, urlOf, watchErrors } from '../e2e-helpers';

test.use({ baseURL: urlOf('ranking') });

const row = (page: Page, name: string) =>
	page.getByRole('row').filter({ has: page.getByRole('rowheader', { name, exact: true }) });

const rating = (page: Page, name: string) => row(page, name).getByRole('cell').last();

test('home page renders without errors, also without players', async ({ page }) => {
	const errors = watchErrors(page);
	await page.goto(urlOf('empty'));
	await expect(page.getByRole('heading', { level: 1 })).toHaveText('Ranking');
	await expect(page.getByText('No member has played yet.')).toBeVisible();
	await expect(page.getByRole('link', { name: 'Add players' })).toBeVisible();
	await expect(page.getByRole('button', { name: 'Enter game' })).toBeHidden();
	await page.screenshot({ path: 'test-results/home-empty.png', fullPage: true });
	expect(errors).toEqual([]);
});

test('enter games, delete the latest one, make a guest a member', async ({ page }) => {
	const errors = watchErrors(page);
	await addPlayer(page, 'Rita', 'Member');
	await addPlayer(page, 'Rolf', 'Member');
	await addPlayer(page, 'Rosa', 'Guest');
	await addPlayer(page, 'Ruth', 'Member');

	await open(page, '/');
	await enterGame(page, 'Rita', 'Rolf', 'White wins');
	await expect(page.getByRole('status')).toContainText('Rita 1210 (+10)');
	await expect(page.getByRole('status')).toContainText('Rolf 1190 (−10)');
	await expect(rating(page, 'Rita')).toHaveText('1210');
	await expect(rating(page, 'Rolf')).toHaveText('1190');
	// Has not played
	await expect(row(page, 'Ruth')).toHaveCount(0);

	// The form is ready for the next game
	await expect(page.getByLabel('White', { exact: true })).toHaveValue('');
	await expect(page.getByRole('radio', { checked: true })).toHaveCount(0);
	await expect(page.getByLabel('Date')).toHaveValue(localDay(new Date()));

	// Rosa 1200, Rita 1210: Rosa is expected to get 0.486 points. 20 × 0.514 = 10.3
	await enterGame(page, 'Rosa (guest)', 'Rita', 'White wins');
	await expect(page.getByRole('status')).toContainText('Rosa 1210 (+10)');
	await expect(rating(page, 'Rita')).toHaveText('1200');
	await expect(row(page, 'Rosa')).toHaveCount(0);
	await expect(page.getByText('Rosa (White) against Rita (Black)')).toBeVisible();
	await page.screenshot({ path: 'test-results/home.png', fullPage: true });

	// "Cancel" in the question deletes nothing
	page.once('dialog', (dialog) => void dialog.dismiss());
	await page.getByRole('button', { name: 'Delete latest game' }).click();
	await expect(page.getByText('Rosa (White) against Rita (Black)')).toBeVisible();

	page.once('dialog', (dialog) => {
		expect(dialog.message()).toBe('Delete the latest game, Rosa against Rita?');
		void dialog.accept();
	});
	await page.getByRole('button', { name: 'Delete latest game' }).click();
	await expect(page.getByRole('status')).toContainText('The game was deleted.');
	await expect(rating(page, 'Rita')).toHaveText('1210');
	await expect(page.getByText('Rita (White) against Rolf (Black)')).toBeVisible();

	// Rosa 1200, Rolf 1190: Rosa is expected to get 0.514 points. 20 × 0.486 = 9.7
	await enterGame(page, 'Rosa (guest)', 'Rolf', 'White wins');
	await expect(page.getByRole('status')).toContainText('Rosa 1210 (+10)');
	await expect(row(page, 'Rosa')).toHaveCount(0);
	await open(page, '/players');
	await page.getByRole('button', { name: 'Make Rosa a member' }).click();
	await expect(page.getByRole('status')).toHaveText('Rosa is a member now.');
	await expect(rating(page, 'Rosa')).toHaveText('1210');
	await page.screenshot({ path: 'test-results/players.png', fullPage: true });

	await open(page, '/');
	await expect(rating(page, 'Rosa')).toHaveText('1210');
	// Rita has 1210 too: they share the first place
	await expect(row(page, 'Rosa').getByRole('cell').first()).toHaveText('1');
	await expect(row(page, 'Rita').getByRole('cell').first()).toHaveText('1');
	expect(errors).toEqual([]);
});
