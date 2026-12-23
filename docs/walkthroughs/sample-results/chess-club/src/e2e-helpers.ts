import { expect, type Page } from '@playwright/test';

/** Each test file has a server with its own database. Nobody adds a player to the empty one. */
export const PORTS = {
	ranking: 4173,
	players: 4174,
	empty: 4175,
	example: 4176,
	entering: 4177,
	headToHead: 4178
};

export const urlOf = (server: keyof typeof PORTS) => `http://localhost:${PORTS[server]}`;

/** Collects everything that goes wrong in the browser, to compare it with [] at the end. */
export function watchErrors(page: Page): string[] {
	const errors: string[] = [];
	page.on('pageerror', (e) => errors.push(e.message));
	page.on('console', (m) => {
		if (m.type() === 'error') errors.push(m.text());
	});
	return errors;
}

/** Opens a page and waits until the forms are enhanced, as they are for a user a moment later. */
export async function open(page: Page, url: string) {
	await page.goto(url, { waitUntil: 'networkidle' });
}

export async function addPlayer(page: Page, name: string, kind: 'Member' | 'Guest') {
	if (new URL(page.url(), 'http://localhost').pathname !== '/players') await open(page, '/players');
	await page.getByLabel('Name').fill(name);
	await page.getByRole('radio', { name: kind }).check();
	await page.getByRole('button', { name: 'Add player' }).click();
	await expect(page.getByRole('status')).toHaveText(
		`${name} was added as a ${kind.toLowerCase()}.`
	);
}

/** Fills in the form on the ranking page and sends it. The names are the labels in the lists. */
export async function enterGame(page: Page, white: string, black: string, result: string) {
	await page.getByLabel('White', { exact: true }).selectOption(white);
	await page.getByLabel('Black', { exact: true }).selectOption(black);
	await page.getByRole('radio', { name: result }).check();
	await page.getByRole('button', { name: 'Enter game' }).click();
}
