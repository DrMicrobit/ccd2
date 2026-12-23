# Walkthrough: A Web Application, from Rough Notes to a Running Server

You have a page of rough notes, and at the end a web application with a database. On the way, you
let an agent turn the notes into a clear description, agree with it on the meaning of the words, and
use the application in your own browser while the agent goes on working.

![The finished application: four players are chosen, and a line chart compares their ratings since October](images/chess-club.png)

Do you want to try it first? The finished application is one of our samples, and you can start it in
a few minutes, without an agent and without cost: [Try Our Result](#try-our-result).

The example is a chess club that wants to know who is the best player. You do not need to know
chess. All you need is this: after each game, the winner's *rating* goes up and the loser's goes
down, and a win against a strong player counts more. The formula for it is called Elo.

- **You need**: ccd2, installed as shown in the [README](../../README.md#install-it), and access to
  Claude Code. You should not be afraid of a command line. New to agents? Start with the
  [browser game](web-game.md): it explains planning, tests and hooks, which this page
  only uses.
- **Time**: the agent worked for a little more than half an hour in total. Add some minutes to
  prepare, and the time to answer its questions and to read what it wrote.
- **Cost**: Claude Code showed about 7.50 dollars for everything on this page. With a Claude plan,
  this counts towards the limits of your plan instead.

All output on this page comes from one real run on Linux, on 23 December 2026, with Claude Code
2.1.356 and the model Opus 5.6. `...` marks what was left out. Your agent will ask, plan and write
something a little different.

This is an example of how to work, not a finished product:
[What Is Missing for Real Use](#what-is-missing-for-real-use).

## Who Does What

| Who | Does what |
|---|---|
| **You** | Write notes, answer questions, correct the plan, use the result |
| **The agent**, Claude Code | Asks, writes the description, the code and the tests |
| **ccd2** | Gives the agent a closed-off workspace, and opens one door to the server in it |
| **The project setup** | Rules and checks as in the browser game, and three *skills* |

A *skill* is a text file with instructions for one kind of task. Claude Code sees only the short
description of each skill, and reads the rest when it needs it. So you can have many of them
without filling the agent's memory.

## 1. Prepare the Workspace

Open a terminal. Create the project home, and get the browser in which the agent tests its work:

| macOS, Linux | Windows |
|---|---|
| `ccd init --profile web ~/projects/chess-club` | `ccd init --profile web C:\projects\chess-club` |
| `ccd fetch --profile web playwright` | `ccd fetch --profile web playwright` |

The first time, this takes some minutes.

The application will have a server, and the server runs in the workspace. Your browser does not. So
open a door between them: in the file `ccd2.conf` in the project home, find the line `#ports=8000`
and change it to

```ini
ports=5173
```

5173 is the port that our web tools use during development. ccd2 opens this one and the nine after
it.

Next, copy the three example skills into the project. Do this in the folder of ccd2:

| macOS, Linux | Windows, in PowerShell |
|---|---|
| `mkdir -p ~/projects/chess-club/chess-club/.claude` | `mkdir C:\projects\chess-club\chess-club\.claude` |
| `cp -r docs/walkthroughs/sample-skills ~/projects/chess-club/chess-club/.claude/skills` | `Copy-Item -Recurse docs\walkthroughs\sample-skills C:\projects\chess-club\chess-club\.claude\skills` |

| Skill | What it does | Who starts it |
|---|---|---|
| [notes-to-prd](sample-skills/notes-to-prd/SKILL.md) | Turns rough notes into a description of one page | Only you |
| [glossary](sample-skills/glossary/SKILL.md) | Keeps a list of the project's words and what they mean | You or the agent |
| [sveltekit-practices](sample-skills/sveltekit-practices/SKILL.md) | Good practices for this kind of application | You or the agent |

They are short, so read them. They belong to your project now: change what you do not like.

At last, write down what you want. Save it as `notes.md` in the project folder
`~/projects/chess-club/chess-club`. These are
[our notes](sample-results/chess-club/notes.md), as they came to mind:

```text
# chess club thing

- we play on thursdays, results are on a paper list, nobody knows who is best right now
- want: web page, enter a match, see the ranking
- score like the real chess players have, elo? everybody starts with 1200 i think
- draws happen too!!
- Anna asked: can I see how my score changed over the season -> some kind of line chart
- about 10-15 members, sometimes a guest plays along
- who played white? would be nice to know, not sure what for
- if two people play 3 games in one evening, is that one match or three?
- typing errors: Tom entered a result against himself in the old excel sheet...
- no login for now, it only runs on the laptop in the club room
- some fake data to try it out, not our real names
- tournaments maybe later
```

Do not tidy up your notes, that is the agent's job.

## 2. Start the Workspace

```bash
ccd ~/projects/chess-club
```

**What ccd2 does**: it makes a new container, shows it only the project folder, opens the door and
turns the firewall on:

```text
Ports            : 5173-5182 (host -> container)
...
Firewall on: home: Anthropic, npm, GitHub, VS Code, SSH; 355 addresses/ranges on TCP 22,443; DNS: resolver
```

The *host* is your own computer. The firewall is for the way out of the workspace, the ports are
for the way in.

Later you will need two command lines in the same workspace: one for the agent, one for the server.
`tmux` gives you as many as you like, so start it first:

```bash
tmux
```

A green line appears at the bottom. Nothing else changes for now. Then add the rules and checks for
web projects, which the [browser game](web-game.md#3-set-up-the-project-for-the-agent)
explains:

```bash
ccd2-web-init
```

It creates the file `CLAUDE.md`, which Claude Code reads at each start. Add two lines to it, with
any editor:

```text
- Use the words of `GLOSSARY.md` everywhere: in documents, code, database and on the screen.
- Read the skill `sveltekit-practices` before you plan or change the application.
```

Why, if the agent can use the skills by itself? Because it decides that from the description, and
sometimes it does not think of it. A line in `CLAUDE.md` is always read.

Save this state with git, so that you can always go back to it. Then start Claude Code:

```bash
git init -b main
git add -A
git commit -m "Notes, rules and skills"
ccy
```

If git says `Please tell me who you are`, as it does on Windows, tell it, and repeat the `commit`:

```bash
git config user.name "Your Name"
git config user.email "you@example.com"
```

Claude Code asks whether you trust the folder. The arrow is on "No, exit", so choose "Yes, I trust
this folder".

## 3. From Notes to a Description

In companies, a description of what is wanted is often called a *PRD* (product requirements
document). It says what you want and why, but not how to build it. Ours has one page:

```text
/notes-to-prd notes.md
```

After half a minute, the agent had read the notes and asked four questions. The first one was the
question that we had written down ourselves:

```text
  │ Your notes ask: if two people play 3 games in one evening, is that one match or three? This also decides
  │ which word we use everywhere.
  ❯ 1. Three games (Recommended)
       Each game is entered on its own, with its own result, white player and rating change. The word is
       "game"; "match" is not used. This is how Elo works for real chess players.
    2. One match
       The evening is entered once with a total, e.g. 2:1, and changes the ratings once. The word is
       "match". White cannot be recorded for each game.
```

The others were about guests, seasons and corrections. Our notes mention all three, but do not say
what should happen. Twice we took what the agent recommended, and twice we wanted something simpler:
no seasons, and only the latest game can be corrected. Each "no" at this point saves you code that
somebody must maintain.

A minute later, the PRD was there. This is a part of it, the
[whole document](sample-results/chess-club/docs/prd/club-ranking.md) is one of our samples:

```text
Example: Player A has 1300, player B has 1200. A is expected to get 0.64 points, B 0.36.

| Result | A | B |
|---|---|---|
| A wins | 1307 (+7) | 1193 (−7) |
| Draw | 1297 (−3) | 1203 (+3) |
| B wins | 1287 (−13) | 1213 (+13) |
```

Such an example with real numbers is worth more than a paragraph of text. You can check it with a
pocket calculator, and later it becomes a test.

Read two parts with care: **Not Included** and **Assumptions**. There the agent says what it decided
without you. We did not like one of the assumptions, so we typed:

```text
The chart should show several players at once, so that they can compare. Change the PRD.
```

## 4. Agree on the Words

Did you notice that our notes say "match" and "score", and the PRD says "game" and "rating"? People
sort out such things by talking. An agent guesses, and next week it may guess differently. Then your
database has a table `match`, and the page says "Game".

So the project has a file `GLOSSARY.md`. We did not have to ask for it: when the agent read the
notes, it saw words with two meanings and used the second skill by itself:

```text
● GLOSSARY.md doesn't exist yet, and the notes use some words loosely (match/game, score, member/guest). I'll
  check the glossary skill before asking questions.
```

To check a document against the glossary, start the skill yourself:

```text
/glossary docs/prd/club-ranking.md
```

This was worth it. The agent found three conflicts in the text that it had written itself a few
minutes earlier:

```text
● Three terms in the PRD conflict with the glossary: "point" (result value versus chart dot), "ranking" (all
  members versus only those who have played), and "user" (a member versus whoever is at the laptop), and those
  calls are yours to make. · summary
```

The second one is more than a question of words. In one place, the PRD had all members in the
ranking, in another place only those who had played. Sooner or later, that becomes a bug. After our
answers, the glossary had these lines, among others:

```text
| **Game** | One game of chess between two players, with one result. Three games in one evening are three games. | match |
| **Point** | What a result is worth in the Elo formula: win 1, draw 0.5, loss 0. Not the rating, and not a dot on a chart. | score |
| **Ranking** | The list of all members who have played at least one game, sorted by rating, best first. | table, ladder |
```

The last column says which words *not* to use. The
[whole glossary](sample-results/chess-club/GLOSSARY.md) is for people too: a new colleague can read
it in two minutes.

## 5. Plan and Build

Save the two documents, then let the agent forget the conversation. All that matters is now in the
PRD and the glossary, and an empty memory keeps the agent quick and to the point. Type these one
after the other:

```text
Commit the PRD and the glossary.
/clear
```

Now ask for a plan. With `@`, you point to a file:

```text
/plan Build the application described in @docs/prd/club-ranking.md.
```

The agent asked two more questions and presented a plan with seven steps. It was better than what we
would have written: for example, it does not store any rating. It stores only by how much each game
changed them, so deleting a game cannot leave a wrong number behind. But one part could not work:

```text
| `pnpm start` | `chess-club.db` | http://localhost:3000 |
...
that the commands also work on Windows. They listen on localhost only and set `ORIGIN`, which
```

There are two mistakes in it, and both are typical for work in a container. We had opened the ports
from 5173 to 5182, not 3000. And a server that listens "on localhost only" can be reached only from
inside the workspace. So we chose "Tell Claude what to change" and typed:

```text
I use the application from outside the container, and only the ports 5173 to 5182 are open. So give
me two commands for development instead: "pnpm dev" with my own games on port 5173, and "pnpm
dev:example" with the example data on port 5174. Both must listen on 0.0.0.0. Leave out the start
commands.
```

`0.0.0.0` means "accept connections from everywhere", not only from inside. The new plan had both
commands, and a danger that we had overlooked:

```text
- Both use `--host 0.0.0.0` and `--strictPort`. Without the latter, Vite would move to the next free
  port when 5173 is taken, and the own games would appear at the address of the example data.
```

Then we chose "Yes, and switch to BYPASS PERMISSIONS (no further prompts) for this session", and the
agent started to build.

About a quarter of an hour later the application was there. These are parts of the report:

```text
● The application is built, and every point under "Done when" in the PRD is met and ticked off. pnpm verify
  passes, also in a fresh clone set up from the README, and it leaves chess-club.db unchanged.
...
  Problems found while testing, now fixed
  - After one game was entered, the date field went empty, so the next game would have been refused.
...
  Good to know
  - There is no login, as the PRD says. Because the application listens on 0.0.0.0, anybody who can reach port
    5173 can enter games.
```

Your agent may stop earlier and ask for a browser of another version, with a command that begins
with `ccd fetch`. We already had the right one from another project. What to do is shown in the
[browser game](web-game.md#5-let-it-work-then-read-the-report).

Even with `ccy`, Claude Code stopped once to ask us: a command was to delete files, and the path
might have been empty by mistake. It was not, so we said yes. If nobody answers for two minutes,
Claude Code blocks such a command.

**What the project setup does**: the skill with the good practices asks for tests with numbers that
were calculated by hand, so the example from the PRD, 1300 against 1200, is now the first test. It
also forbids tests to touch your own data. That is why the report says that `chess-club.db` is
unchanged.

## 6. Use It from Your Computer

Now you need the second command line. Press Ctrl+B, let go, then press `c`. You get a new window,
and the agent goes on in the first one. The line at the bottom shows both. Start the server with
the example data:

```bash
pnpm dev:example
```

```text
  VITE v8.4.5  ready in 850 ms
  ➜  Local:   http://localhost:5174/
  ➜  Network: http://10.88.0.63:5174/  eth0
```

Open <http://localhost:5174> in the browser of your computer, as you open any other page. Enter a
game, delete it again, and look at the chart.

```text
 Your computer                    Workspace (container)
┌───────────────────────┐        ┌──────────────────────────────────┐
│ browser               │        │ tmux window 0: Claude Code       │
│ localhost:5174  ──────┼─ door ─┼▶ tmux window 1: server on 5174   │
│                       │  5174  │        │                         │
│ project folder  ◀─────┼─ same ─┼▶ project folder, with example.db │
└───────────────────────┘ folder └──────────────────────────────────┘
```

| Keys | What they do |
|---|---|
| Ctrl+B, then `c` | Open a new window |
| Ctrl+B, then `0` or `1` | Go to window 0 or 1 |
| Ctrl+C | Stop the server in this window |

More keys are in [Running Servers Next to Claude](../guide.md#running-servers-next-to-claude).

> **Only your own computer can open the page.** To show it on a phone or to a colleague, write
> `ports=5173:lan` in `ccd2.conf` and start the workspace again. The door is then open to your whole
> network, and there is no login, so do not do this with real data in a café or a hotel. Details are
> under `--ports` in [Commands and Options](../guide.md#commands-and-options).

**What ccd2 does**: it forwards the ports from `ccd2.conf`, nothing else. If the page does not open,
check two things: is the port one of those in the line `Ports` at the start, and does the server
listen on `0.0.0.0`?

The agent runs in the same `tmux`, so it can read the other window. If something looks strange, you
do not have to copy error messages. We entered a game of a player against themselves, like Tom in
our notes. Then we went back to window 0 and asked:

```text
The server runs in the second tmux window. Look at its output: is everything all right?
```

```text
● Yes, everything is all right. pnpm dev:example is running on port 5174 with no errors or warnings, and it
  still answers.
...
  - 400 POST /?/enterGame: this isn't a fault. The server refused an entry, for example because a player was
    missing or the same player was chosen twice, and the page should have shown a message saying what to
    correct. The log doesn't say which reason it was.
```

For your own games, open a third window and start `pnpm dev`. Its address is
<http://localhost:5173>, and its data is in another file, `chess-club.db`.

## 7. A Small Ticket, the Same Way

The first version is never the last one. This time the notes are a ticket of three lines. Save it as
`ticket.md` in the project folder ([our file](sample-results/chess-club/ticket.md)):

```text
# ticket: who beats whom

- Ben says he always loses against Carla. is that true?
- coloured table, everybody against everybody, see at once who is strong against whom
- somewhere on the ranking page, or own page?
```

Leave the server running and the page open in your browser. The agent did its work on a git branch
of its own, so finish that first, in window 0. Type these one after the other:

```text
Merge the finished work into main.
/clear
/notes-to-prd ticket.md
```

Again there were four questions. For one of them, the agent had looked into the database first:

```text
  │ How should pairs with very few games be coloured? One win in one game is 100%, but says little. In the
  │ example data, 24 of the 34 pairs who have played each other have only 1 or 2 games.
```

We counted: that is correct. The result is a
[shorter PRD](sample-results/chess-club/docs/prd/head-to-head.md) and a new word in the glossary,
*head-to-head*. For a job of this size, you do not need a separate plan:

```text
Build it: @docs/prd/head-to-head.md. It is small, so no separate plan.
```

After a minute and a half, a new entry appeared in the menu of the open page. Nobody had reloaded
it: the server notices each changed file and tells the browser. So you can watch the work, but
do not judge it before the agent has finished. That was after 7 minutes, with 93 unit tests and 17
browser tests passed:

![A table of ten players against each other. Blue cells: won most games, red cells: lost most games](images/chess-club-head-to-head.png)

The agent chose blue and red, and not green, for people who cannot tell red from green. We had not
thought of that.

## 8. Leave and Come Back

Let the agent save its work (`Commit this to main, together with the ticket.`) and type `/exit`.
Then end `tmux` with all its windows, and leave the workspace:

```bash
tmux kill-server
exit
```

**What ccd2 does**: it deletes the container, and the servers in it stop. The project stays, and so
does the database: it is a file in the project folder. A player that we had added was still there
after the next start:

```bash
ccd ~/projects/chess-club
pnpm dev                 # in the workspace
```

## Try Our Result

The application is in [sample-results/chess-club](sample-results/chess-club/), as the agent built
it. Only its rules and skills are left out. You need ccd2, but no access to Claude Code. If the
workspace from the steps above is still running, leave it first, as both use the same ports.

Create a project home and copy the sample into it. Do this in the folder of ccd2:

| macOS, Linux | Windows, in PowerShell |
|---|---|
| `ccd init --profile web ~/projects/chess-demo` | `ccd init --profile web C:\projects\chess-demo` |
| `cp -r docs/walkthroughs/sample-results/chess-club/. ~/projects/chess-demo/chess-demo/` | `Copy-Item -Recurse docs\walkthroughs\sample-results\chess-club\* C:\projects\chess-demo\chess-demo\` |

Start the workspace, get the packages, and start the server with the example data:

```bash
ccd --ports 5173 ~/projects/chess-demo
pnpm install             # in the workspace, only once
pnpm dev:example
```

Open <http://localhost:5174> in your browser and try this:

- Enter a game. Who gains more, a strong player who wins, or a weak one?
- Enter a game of a player against themselves. What does the page say?
- Compare some players under *Chart*, then look for surprises under *Head-to-head*.

The example data is made anew at each start. To begin with an empty database that keeps your games,
stop the server with Ctrl+C, then:

```bash
cp .env.example .env     # only once
pnpm dev
```

This one is at <http://localhost:5173>. Add some players first. Ctrl+C and `exit` end it all.

The sample is for trying out, not for real use: we do not maintain it, so its packages get old. To
go on building with an agent, add the rules and skills as in steps 1 and 2.

## Behind the Scenes, for Developers

### The Parts in Plain Words

| Part | What it is |
|---|---|
| [SvelteKit](https://svelte.dev/docs/kit) | The *framework*: pages in the browser and the code on the server in one project |
| [SQLite](https://sqlite.org) | A database in a single file, without a server of its own |
| [Drizzle](https://orm.drizzle.team) | Describes the tables in TypeScript, so that the type check also finds wrong database queries |
| Migration | A file with the steps that change the database from one version to the next. Your data survives |
| [Chart.js](https://www.chartjs.org) | Draws the line chart |

The example rules of the `web` profile choose SvelteKit, Drizzle and SQLite, the agent chose
Chart.js. ccd2 runs one container for each session, so there is no place for a separate database
server such as PostgreSQL. For a tool in one team, SQLite is often enough.

### Rule, Skill or Hook?

| | When it works | Good for | Here |
|---|---|---|---|
| **Rule**, in `CLAUDE.md` | Always read, but only a request | A few lines that are always true | Use the words of the glossary |
| **Skill** | Read when needed | Instructions for one kind of task | Notes to PRD |
| **Hook** | Always runs at its event, as a program | What must not depend on the agent's memory | Run all checks before the agent stops |

Begin with a rule. If it gets long, make it a skill. If it must never be forgotten, make it a hook.

Choose the event of a hook with care. In our run, the agent changed all files through the shell, so
a hook on Claude Code's own editing tools would never have run. A check when the agent wants to stop
sees the result, no matter how it came about.

### What We Checked Ourselves

The agent wrote the code and also the tests, so we did not rely on its report alone. A small script
of our own calculated the ratings of all 74 example games and the 100 cells of the coloured table
again. There was no difference. You can do such a check too: take three games and a pocket
calculator.

The agent's real mistakes were not in the calculations. They were about things that it could not
see: which ports were open, and from where we wanted to use the application. Write such facts down
early, in the notes or in `CLAUDE.md`.

### What Is Missing for Real Use

- **A login.** Everybody who can open the page can enter and delete games.
- **A proper start.** `pnpm dev` is a server for development. For daily use, the application must be
  built and run outside the workspace.
- **A backup** of `chess-club.db`. It is not in git, on purpose.
- **Corrections** of older games, and of names with typing errors. We left them out in the PRD.

Each of these can be your next ticket.

## Where to Go from Here

Take a page of your own notes and try only steps 3 and 4. They need no server and no web project,
and the first two skills work in every project. You will see at once how clear your idea is.

Then see:

- [How ccd2 Works](../how-it-works.md): what is protected, what is not, and more settings
- [Running Servers Next to Claude](../guide.md#running-servers-next-to-claude) and
  [Web Development](../guide.md#web-development): all details of `tmux`, ports and the `web` profile
- [Skills](https://code.claude.com/docs/en/skills) in the documentation of Claude Code: how to
  write your own
