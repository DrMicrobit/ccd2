import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { defineConfig, devices } from '@playwright/test';
import { PORTS } from './src/e2e-helpers';

// The tests have their own databases, in a new directory for each run. The workers read this file
// too: they get the directory from the main process.
const directory = (process.env.E2E_DIRECTORY ??= mkdtempSync(path.join(tmpdir(), 'chess-club-')));

function server(port: number, command: string, env: Record<string, string>) {
	return {
		command: `${command} --port ${port} --strictPort`,
		port,
		reuseExistingServer: false,
		env: {
			DATABASE_URL: `file:${path.join(directory, `${port}.db`)}`,
			CACHE_DIRECTORY: `node_modules/.vite-test-${port}`,
			...env
		}
	};
}

export default defineConfig({
	testDir: 'src',
	testMatch: '**/*.e2e.{ts,js}',
	forbidOnly: true,
	// Each test file has its own server and database, so the files can run at the same time.
	// The tests in a file run one after the other.
	fullyParallel: false,
	workers: 3,
	globalTeardown: './playwright.teardown.ts',
	projects: [{ name: 'chromium', use: { ...devices['Desktop Chrome'] } }],
	// Playwright starts them one after the other, so one build is enough
	webServer: [
		server(PORTS.ranking, 'pnpm build && pnpm preview', {}),
		server(PORTS.players, 'pnpm preview', {}),
		server(PORTS.entering, 'pnpm preview', {}),
		server(PORTS.headToHead, 'pnpm preview', {}),
		server(PORTS.empty, 'pnpm preview', {}),
		server(PORTS.example, 'pnpm preview', { EXAMPLE_DATA: 'true' })
	]
});
