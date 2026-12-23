# Web Project Rules (ccd2 web kit)

This project runs in a ccd2 container (profile `web`): Node.js 24, pnpm, Playwright's
Chromium libraries, `sqlite3`. Work so that every change is checked by a command,
without a human looking at it.

## Stack

- **Playwright version of a new project**: before you create it, run
  `ccd2-playwright-check`. It names the version to use, whose browser is already here;
  put it in place of `<version>` below. Not the newest one from npm: its browser may be
  missing. If the check names no version, stop and give the user the `ccd fetch ...`
  command for the newest one: `ccd fetch --profile web playwright`, to run on the host.
  An existing project keeps its version.

- **Browser game** (canvas, arcade style): `pnpm create vite . --template vanilla-ts
  --no-interactive`, then `pnpm add -D typescript@~6.0 eslint @eslint/js
  typescript-eslint prettier vitest` (TypeScript 6, as SvelteKit uses:
  typescript-eslint and the TypeScript language server do not support 7 yet) and
  `pnpm add -D -E @playwright/test@<version>`.
  Plain TypeScript and the Canvas 2D API; Phaser only when the game needs scenes,
  physics or sprite animation. Keep the game logic (state, rules, collisions) in pure
  TypeScript modules without DOM access, driven by a fixed time step and a seedable
  random number generator, so that unit tests can play it deterministically. The
  rendering and input layer stays thin.

- **Web application** (data, forms, users, statistics): SvelteKit, created without
  prompts by

  ```sh
  pnpm dlx sv create . --template minimal --types ts --add prettier eslint \
    vitest="usages:unit" playwright="demo:no" drizzle="database:sqlite+sqlite:libsql" \
    sveltekit-adapter="adapter:node" --no-install --no-dir-check
  pnpm add -D -E @playwright/test@<version>   # installs all other packages too
  ```

  (not `--install pnpm`: it makes the project download its own Node.js, which the
  firewall blocks; the container has the right one.)

  Add `better-auth="demo:password"` when users must log in. Keep the generated
  configuration and extend it. Svelte 5 runes only (`$state`, `$derived`, `$props`,
  `$effect`); no Svelte 4 syntax (`export let`, `$:`, stores for local state). Server
  code in `+page.server.ts` / `+server.ts`, forms via form actions. Charts: Chart.js
  or LayerChart.

- The database is an SQLite file inside the project (git-ignored); schema changes only
  via Drizzle migrations (`pnpm db:generate`, `pnpm db:migrate`). Look into it with
  `sqlite3`.

- Add a dependency only when it saves real work; prefer the platform and the
  framework.

## Package Manager

- pnpm (`pnpm add`, `pnpm add -D`, `pnpm exec`, `pnpm dlx`); never npm or yarn.
- pnpm refuses dependency build scripts it has not been told to trust
  (`ERR_PNPM_IGNORED_BUILDS`): approve exactly the packages it names with
  `pnpm approve-builds <pkg>...`, never `--all`.
- Other requests of dependencies ("Packages awaiting approval", e.g. agent skills)
  are the user's decision: mention them, don't approve them.

## Checks

`package.json` must have a `verify` script that runs every check below and fails on
any problem. Claude Code's Stop hook (`.claude/hooks/verify.sh`) runs it whenever
files changed and sends you back to work until it passes. Set `verify` up first,
before the features.

Do not wait for that hook: after each batch of changes, run Prettier (`--write`), the
type check and ESLint yourself, and fix what they report before you go on. Nothing
else does it for you: the TypeScript plugin only reports after the tools `Edit` and
`Write`, not after changes through the shell.

- SvelteKit (its `check` is svelte-check, `lint` is Prettier and ESLint):

  ```json
  "verify": "pnpm check --fail-on-warnings && pnpm lint && vitest run && playwright test"
  ```

- Vite game:

  ```json
  "verify": "tsc --noEmit && prettier --check . && eslint . && vitest run && playwright test"
  ```

- TypeScript `strict: true`, plus `noUncheckedIndexedAccess`; no `any`, no
  `@ts-ignore`, no disabled lint rules to get a check to pass.

- ESLint with typescript-eslint's type-checked rules (and eslint-plugin-svelte).

- Vitest for logic: every rule of the game, every calculation and every server
  function that needs no browser.

- Playwright for the running app: `webServer` runs `pnpm build && pnpm preview`
  (port 4173), `forbidOnly: true`, Chromium only. Run `playwright test`, not
  `playwright install && ...` (the SvelteKit template's `test:e2e` installs every
  browser). At least one smoke test per page (below); for each form, one test that
  submits it and checks the result.

- Never weaken a check to get green: fix the cause, or ask.

### Smoke Test

`src/routes/home.e2e.ts` in SvelteKit (its `testMatch` is `**/*.e2e.{ts,js}`), or
`e2e/home.spec.ts` in a Vite game:

```ts
import { expect, test } from '@playwright/test';

test('home page renders without errors', async ({ page }) => {
  const errors: string[] = [];
  page.on('pageerror', (e) => errors.push(e.message));
  page.on('console', (m) => {
    if (m.type() === 'error') errors.push(m.text());
  });
  await page.goto('/');
  await expect(page.locator('body')).toBeVisible(); // for a game: the canvas
  await page.screenshot({ path: 'test-results/home.png', fullPage: true });
  expect(errors).toEqual([]);
});
```

After visual changes, look at the screenshots in `test-results/` (read the PNG): a
passing test does not prove that a page or a game frame looks right.

## In This Container

- Browsers live in the shared volume `/ms-playwright`, one per Playwright version. Do
  not install them here: the firewall blocks the download hosts. After installing or
  updating dependencies, and when a test reports a missing browser, run
  `ccd2-playwright-check`. If it reports a missing browser, stop and give the user the
  `ccd fetch ...` command it prints, to run on the host. Never `--with-deps`: the system
  libraries are in the image, and there is no root.
- Dev and preview servers must listen on all interfaces to be reachable from the
  host: `pnpm dev --host 0.0.0.0`. The user starts the container with
  `ccd --ports 5173` (dev) or `--ports 4173` (preview).
- Stop servers you started in the background when you are done.
- Git-ignore `node_modules/`, `test-results/`, `playwright-report/`, `.svelte-kit/`,
  `build/`, `dist/` and the database file.
