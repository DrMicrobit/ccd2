# Chess Club

The ranking of the chess club: enter games, see who is the best player right now, compare in a
chart how ratings changed, and look up who is strong against whom. What it does and why is in
[docs/prd/](docs/prd/), the words it uses are in [GLOSSARY.md](GLOSSARY.md).

## Install

Needs Node.js 24 and pnpm.

```sh
pnpm install
cp .env.example .env
```

## Use

| Command | What it opens | Address |
|---|---|---|
| `pnpm dev` | Your own games | <http://localhost:5173> |
| `pnpm dev:example` | Example data with invented names | <http://localhost:5174> |

Both can run at the same time. They listen on all network interfaces, so that they can be reached
from outside the container. There is no login: anybody who can reach the port can enter games.

The example data is made anew at each start, so nothing you enter there is kept.

## Your Games

All players and games are in the file `chess-club.db` in this directory. It is not in git. To back
it up, stop the application and copy the file.

The tables are created and updated when the application starts.

## Change the Application

- `pnpm verify` runs all checks: types, lint, unit tests and browser tests. The tests use their own
  databases, never `chess-club.db` or `example.db`.
- After a change of `src/lib/server/db/schema.ts`, run `pnpm db:generate` and look at the new file
  in `drizzle/`. Make a backup of `chess-club.db` before you start the application again.
