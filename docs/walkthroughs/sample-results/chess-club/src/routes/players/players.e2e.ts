import { expect, test } from '@playwright/test';
import { addPlayer, open, urlOf, watchErrors } from '../../e2e-helpers';

test.use({ baseURL: urlOf('players') });

test('players page renders without errors, also without players', async ({ page }) => {
	const errors = watchErrors(page);
	await page.goto(`${urlOf('empty')}/players`);
	await expect(page.getByRole('heading', { level: 1 })).toHaveText('Players');
	await expect(page.getByText('There are no players yet.')).toBeVisible();
	await page.screenshot({ path: 'test-results/players-empty.png', fullPage: true });
	expect(errors).toEqual([]);
});

test('a new player has a rating of 1200', async ({ page }) => {
	await addPlayer(page, 'Paul', 'Guest');
	const paul = page.getByRole('row', { name: 'Paul' });
	await expect(paul).toContainText('Guest');
	await expect(paul).toContainText('1200');

	// The form is ready for the next player, who is a member unless chosen otherwise
	await expect(page.getByLabel('Name')).toHaveValue('');
	await page.getByLabel('Name').fill('Petra');
	await page.getByRole('button', { name: 'Add player' }).click();
	await expect(page.getByRole('status')).toHaveText('Petra was added as a member.');
});

test('a refused player keeps what was typed', async ({ page }) => {
	await addPlayer(page, 'Pia', 'Member');
	await open(page, '/players');

	await page.getByRole('button', { name: 'Add player' }).click();
	await expect(page.getByRole('alert')).toHaveText('Please enter a name.');

	await page.getByLabel('Name').fill('PIA');
	await page.getByRole('radio', { name: 'Guest' }).check();
	await page.getByRole('button', { name: 'Add player' }).click();
	await expect(page.getByRole('alert')).toContainText('There is already a player called Pia.');
	await expect(page.getByLabel('Name')).toHaveValue('PIA');
	await expect(page.getByRole('radio', { name: 'Guest' })).toBeChecked();
});
