import { expect, test, type Page } from '@playwright/test';
import { open, urlOf, watchErrors } from '../../e2e-helpers';

test.use({ baseURL: urlOf('example') });

const chart = (page: Page) => page.getByRole('img');
const choose = (page: Page, name: string) => page.getByRole('checkbox', { name }).check();

/** The column of a player in the table, newest first, without the days on which they did not play */
async function ratingsInTable(page: Page, name: string): Promise<string[]> {
	const names = await page.getByRole('columnheader').allTextContents();
	const cells = page.locator(`tbody tr > :nth-child(${names.indexOf(name) + 1})`);
	return (await cells.allTextContents()).filter((text) => text !== '');
}

/** Whether something is drawn in this colour */
const hasColour = (page: Page, colour: [number, number, number]) =>
	page.locator('canvas').evaluate((canvas: HTMLCanvasElement, [red, green, blue]) => {
		const { data } = canvas.getContext('2d')!.getImageData(0, 0, canvas.width, canvas.height);
		for (let i = 0; i < data.length; i += 4) {
			if (data[i] === red && data[i + 1] === green && data[i + 2] === blue) return true;
		}
		return false;
	}, colour);

const BLUE_OF_QUINN: [number, number, number] = [0x25, 0x7d, 0xe0];
const ORANGE_OF_ROB: [number, number, number] = [0xf4, 0x72, 0x30];

test('chart page renders without errors, also without players', async ({ page }) => {
	const errors = watchErrors(page);
	await page.goto(`${urlOf('empty')}/chart`);
	await expect(page.getByText('There are no players yet.')).toBeVisible();
	await page.goto('/chart');
	await expect(page.getByRole('heading', { level: 1 })).toHaveText('Chart');
	await expect(page.getByText('Choose one or more players')).toBeVisible();
	await expect(chart(page)).toBeHidden();
	expect(errors).toEqual([]);
});

test('one player, several players, everybody', async ({ page }) => {
	const errors = watchErrors(page);
	await open(page, '/chart');

	await choose(page, 'Quinn Queensley');
	await expect(chart(page)).toHaveAccessibleName('Line chart of the ratings of Quinn Queensley');
	expect(await hasColour(page, BLUE_OF_QUINN)).toBe(true);
	expect(await hasColour(page, ORANGE_OF_ROB)).toBe(false);
	await page.screenshot({ path: 'test-results/chart-1.png', fullPage: true });

	await choose(page, 'Rob Rook');
	await choose(page, 'Gus Gambit (guest)');
	await expect(chart(page)).toHaveAccessibleName(/Gus Gambit, Quinn Queensley, Rob Rook$/);
	expect(await hasColour(page, BLUE_OF_QUINN)).toBe(true);
	expect(await hasColour(page, ORANGE_OF_ROB)).toBe(true);
	await page.screenshot({ path: 'test-results/chart-3.png', fullPage: true });

	// The choice is in the address
	await page.reload();
	await expect(page.getByRole('checkbox', { checked: true })).toHaveCount(3);

	await page.getByRole('link', { name: 'everybody' }).click();
	await expect(page.getByRole('checkbox', { checked: true })).toHaveCount(11);
	await expect(page.getByText('Without a game so far: Nora Newcomer.')).toBeVisible();
	await page.screenshot({ path: 'test-results/chart-everybody.png', fullPage: true });

	await page.getByRole('link', { name: 'nobody' }).click();
	await expect(page.getByRole('checkbox', { checked: true })).toHaveCount(0);
	await expect(chart(page)).toBeHidden();
	expect(errors).toEqual([]);
});

test('the last value of each line is the current rating', async ({ page }) => {
	await open(page, '/');
	const members = page.locator('tbody tr');
	await expect(members).toHaveCount(8);
	const current = new Map<string, string>();
	for (const row of await members.all()) {
		current.set(
			await row.getByRole('rowheader').innerText(),
			await row.getByRole('cell').last().innerText()
		);
	}

	await open(page, '/chart');
	await page.getByRole('link', { name: 'everybody' }).click();
	await expect(chart(page)).toBeVisible();
	for (const [name, rating] of current) {
		expect((await ratingsInTable(page, name))[0], name).toBe(rating);
	}
});

test('shows the values of a day at the pointer', async ({ page }) => {
	await open(page, '/chart?player=1&player=2');
	await page.locator('canvas').scrollIntoViewIfNeeded();
	const before = await page.locator('canvas').screenshot();
	await page.locator('canvas').hover({ position: { x: 500, y: 200 } });
	await page.screenshot({ path: 'test-results/chart-pointer.png' });
	expect(await page.locator('canvas').screenshot()).not.toEqual(before);
});

test('says on every page that it is example data, but not with real games', async ({ page }) => {
	for (const path of ['/', '/chart', '/head-to-head', '/players']) {
		await page.goto(path);
		await expect(page.getByText('Example data.')).toBeVisible();
		await page.goto(urlOf('empty') + path);
		await expect(page.getByRole('heading', { level: 1 })).toBeVisible();
		await expect(page.getByText('Example data.')).toBeHidden();
	}
});
