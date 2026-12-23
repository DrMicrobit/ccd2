import { expect, test } from '@playwright/test';
import { localDay } from '../lib/day';
import { addPlayer, enterGame, open, urlOf } from '../e2e-helpers';

test.use({ baseURL: urlOf('entering') });

test('a refused game keeps what was typed', async ({ page }) => {
	await addPlayer(page, 'Sven', 'Member');
	await addPlayer(page, 'Suse', 'Member');
	await open(page, '/');
	const white = page.getByLabel('White', { exact: true });
	const black = page.getByLabel('Black', { exact: true });

	await enterGame(page, 'Sven', 'Sven', 'Draw');
	await expect(page.getByRole('alert')).toHaveText(
		'Sven cannot play against themselves. Please choose two different players.'
	);
	await expect(white.locator('option:checked')).toHaveText('Sven');
	await expect(black.locator('option:checked')).toHaveText('Sven');
	await expect(page.getByRole('radio', { name: 'Draw' })).toBeChecked();
	await page.screenshot({ path: 'test-results/home-refused.png', fullPage: true });

	await enterGame(page, 'Sven', 'Suse', 'Draw');
	await expect(page.getByRole('status')).toContainText('Sven 1200 (±0)');
	await expect(page.getByRole('alert')).toBeHidden();
	await expect(white).toHaveValue('');
	await expect(black).toHaveValue('');
});

test('a game that is not the latest any more is not deleted', async ({ page, context }) => {
	await addPlayer(page, 'Tara', 'Member');
	await addPlayer(page, 'Theo', 'Member');
	await open(page, '/');
	await enterGame(page, 'Tara', 'Theo', 'White wins');
	await expect(page.getByRole('status')).toContainText('Tara 1210');

	const oldTab = await context.newPage();
	await open(oldTab, '/');
	await enterGame(page, 'Theo', 'Tara', 'Draw');
	await expect(page.getByText('Theo (White) against Tara (Black)')).toBeVisible();

	oldTab.once('dialog', (dialog) => void dialog.accept());
	await oldTab.getByRole('button', { name: 'Delete latest game' }).click();
	await expect(oldTab.getByRole('alert')).toContainText('not the latest game any more');

	await open(page, '/');
	await expect(page.getByText('Theo (White) against Tara (Black)')).toBeVisible();
});

test('a page that stayed open shows the date of today when the user comes back', async ({
	page
}) => {
	await addPlayer(page, 'Uwe', 'Member');
	await addPlayer(page, 'Ute', 'Member');
	await open(page, '/');
	const today = localDay(new Date());
	const date = page.getByLabel('Date');

	// The answer of the server as it was a week ago, then the real one again
	const pageData = '**/__data.json*';
	await page.route(pageData, async (route) => {
		const response = await route.fetch();
		await route.fulfill({
			response,
			body: (await response.text()).replaceAll(today, '2020-01-02')
		});
	});
	const comeBack = () => page.evaluate(() => window.dispatchEvent(new Event('focus')));
	await comeBack();
	await expect(date).toHaveValue('2020-01-02');
	await page.unroute(pageData);
	await comeBack();
	await expect(date).toHaveValue(today);

	// But a date that the user has entered stays
	await date.fill('2020-05-07');
	await comeBack();
	await page.waitForLoadState('networkidle');
	await expect(date).toHaveValue('2020-05-07');
	// It is before the latest game of the tests above, so the browser marks it and sends nothing
	await enterGame(page, 'Uwe', 'Ute', 'Draw');
	expect(await date.evaluate((input: HTMLInputElement) => input.validity.rangeUnderflow)).toBe(
		true
	);
	await expect(page.getByRole('status')).toBeHidden();
});
