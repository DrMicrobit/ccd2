# Walkthrough: A Browser Game, and You Stay in Control

You give an agent a job, correct its plan, let it work alone, and check the result. The job is a
game, *Nebula Raiders*, but the steps are the same for the web tool your team is waiting for.

![Nebula Raiders: rows of glowing pixel raiders above four blue shields and the player's green ship](images/nebula-raiders.png)

Do you want to play first? Here is our result:
[nebula-raiders.html](sample-results/web-game/nebula-raiders.html). Open it with a double-click in
your ccd2 folder, below `docs`. If you read this page on a website such as GitHub, download the file
first, as the link only shows its source text. The file is as the agent built it, with
the requests that you see on this page.

- **You need**: ccd2, installed as shown in the [README](../../README.md#install-it), and access to
  Claude Code. You do not need to know how to program.
- **Time**: about 10 minutes to prepare, only once, and about 15 minutes in which the agent works
  alone.
- **Cost**: Claude Code showed about 3.90 dollars for everything on this page. With a Claude plan,
  this counts towards the limits of your plan instead.

All output on this page comes from one real run on Linux, on 23 December 2026, with Claude Code
2.1.357 and the model Opus 5.6. `...` marks what was left out. Your agent will ask, plan and write
something a little different. New to all this, and on Windows? The [first walkthrough](quickdemo.md)
explains each click.

## Who Does What

| Who | Does what |
|---|---|
| **You** | Give the job, correct the plan, judge the result |
| **The agent**, Claude Code | Plans, writes the code and the tests |
| **ccd2** | Gives the agent a closed-off workspace, with tools and a firewall |
| **The project setup** | Tells the agent how to work in this project, and how to check its work |

The *project setup* is a handful of files in your project. Writing them is now part of a
developer's work, and good results depend on it. ccd2 cannot do that for you, as every project
is different. It only brings an example for web projects, which we use here.

## 1. Prepare the Workspace

Open a terminal. Create the project home, with the tools for web projects:

| macOS, Linux | Windows |
|---|---|
| `ccd init --profile web ~/projects/nebula` | `ccd init --profile web C:\projects\nebula` |

From here on, the page shows the paths of macOS and Linux. Next, get the browser in which the agent
will test its work. This command is the same everywhere:

```bash
ccd fetch --profile web playwright
```

**What ccd2 does**: it builds the toolbox for web projects, then downloads the browser. In our run
that took 4 minutes. The agent is not there yet, and the download cannot see your files:

```text
Network          : open - no firewall, no project, no ~/.claude, no agent
```

**Where the settings are**: in the file `ccd2.conf` in the project home. It now contains the line
`profile=web`. All other settings are in it too, each with a short explanation, but switched off
with a `#` at the start of the line. You can open the file with any editor. The next steps show some
of these settings.

## 2. Start the Workspace

```bash
ccd ~/projects/nebula
```

You are now in the workspace, a small Linux system with its own command line.

**What ccd2 does**: it makes a new container, shows it only the project folder, and turns the
firewall on before the agent can start. The first time, it also installs Claude Code.

```text
Project dir      : /home/node/projects/nebula/nebula (at /workspace/nebula)
...
Firewall on: home: Anthropic, npm, GitHub, VS Code, SSH; 355 addresses/ranges on TCP 22,443; DNS: resolver
```

**A setting to change**: if the agent needs one more address, add it to `ccd2.conf`. It takes effect
at the next start.

```ini
firewall-allow=gitlab.com
```

## 3. Set Up the Project for the Agent

A new colleague needs to know how your team works: which tools you use, and what must be checked
before something is finished. So does an agent. Copy the example into the project:

```bash
ccd2-web-init
```

```text
ccd2-web-init: /workspace/nebula
  added      .claude/ccd2-web.md
  added      .claude/settings.json
  added      .claude/hooks/verify.sh
  added      CLAUDE.md
...
```

- **The rules**, `CLAUDE.md` and `ccd2-web.md`: which tools to use, how to build a game or a web
  application, and to test everything. Claude Code reads `CLAUDE.md` at each start.
- **A script**, `verify.sh` in `hooks`: Claude Code runs it before the agent stops, to check
  everything. `settings.json` tells it to do so.

This command is a courtesy for web projects. ccd2 does not need these files, and the other profiles
have no such example. In your own projects you write them yourself, or let the agent draft them and
correct the draft. A small job, such as explaining an old script, needs none of this.

**A setting to change**: the files now belong to your project, so read them and change what you do
not like. For example, add a rule of your own to `CLAUDE.md`, in plain words: `All text that the
player sees is in German.`

Now start Claude Code:

```bash
ccy
```

`ccy` starts it so that it does not ask before each command. The first time, it wants you to log in
and to confirm a few things. If it does not ask for a login, type `/login`.

## 4. Correct the Plan

A wrong idea is cheap to correct in a plan, and expensive in finished code. So ask for a plan first.
In Claude Code, type `/plan`, then the job:

```text
Create a single page HTML file with which I can play "Nebula Raiders", a Space Invaders like game,
on a modern browser.
```

The agent may ask you a few questions first. Ours wanted to know how to build the game, how far to
go beyond the original, and which style and controls we like. We took what it recommended, and only
the keyboard:

```text
How far should the gameplay go beyond the original Space Invaders?
❯ 1. Classic plus extras (Recommended)
     Classic rules (marching formation, crumbling shields, bonus UFO, lives, waves) plus power-ups, diving
     raiders and a boss every 5th wave.
  2. Faithful classic
...
```

Within a minute or two you get the plan. You do not have to understand every line. Look for:

- **The result**: is this what you want, and where will it be?
- **Decisions you did not make**: do you agree with them?
- **The tests**: how will the agent find out that it works?
- **What is not included**: is something missing that you need?

We missed something, so we chose "Tell Claude what to change" and typed one sentence:

```text
Let the player choose between easy, normal and hard on the title screen.
```

The new plan had an answer to a question we had not even asked, what "hard" means:

```text
| | Easy | Normal | Hard |
|---|---|---|---|
| Lives | 4 | 3 | 2 |
| Formation speed | 80% | 100% | 120% |
| Raider fire rate and shot speed | lower | standard | higher |
...
```

It also had new tests for the three levels. Repeat this until you like the plan. Then choose "Yes,
and switch to BYPASS PERMISSIONS (no further prompts) for this session". That sounds alarming, but
it is what the workspace is for. The agent can damage this project, but it does not see your
documents. The exact list is in [What Is Not Protected](../how-it-works.md#what-is-not-protected).

**What the project setup does**: its rules shape the plan. We did not ask for automatic tests, the
rules did. That is why a job of one sentence led to a plan with tests.

> With `ccy`, planning first is an instruction to the agent, not a lock: Claude Code does not stop
> it from changing files. If you want to be asked, start with `claude` instead.

## 5. Let It Work, Then Read the Report

Now you can do something else. If you watch, you see that the agent also checks its own work. Ours
wrote a small program that plays the game, and found that "hard" was not as hard as planned:

```text
● Two of these look like test mistakes and one (never three divers on hard) is a real balance gap. I'll
  measure before changing anything.
```

After 10 minutes it stopped, with a written game and a problem:

```text
● This failure is the missing browser and nothing else. All 11 browser tests stop at launch because Playwright
  1.66.1 needs Chromium build 1260 and only 1248 is installed. ...

  1. Fetch the browser (recommended). Run this on the host, then tell me to continue:
  ccd fetch --profile web playwright 1.66.1
```

*Playwright* is the test tool, and each version needs its own browser. The project got a newer
version than the one from step 1. This can happen to you too. The agent may not download browsers
itself, the rules and the firewall see to that, so it asks you. The *host* is your own computer:
open a second terminal there and run the command from the message. In our run that took one minute.
Then tell the agent:

```text
The browser is there now. Continue.
```

Now it could look at pictures of the screen, and saw what no other check had found:

```text
● The screenshots look right, but enemy shots are too faint and raiders show through the PAUSED and GAME OVER
  titles. I'm fixing both, then capturing real play to check divers, the UFO and power-ups.
```

Two minutes later it was done:

```text
● Nebula Raiders is finished: double-click /workspace/nebula/nebula-raiders.html to play. ...

  pnpm verify now passes completely, with 66 unit tests and 11 browser tests. ...

  What only you can judge
  - Sound: the tests confirm that it causes no errors and that M switches it off and on, but I can't hear it.
  - Difficulty: I balanced it with a scripted player, not a human. ...
```

Read such a report to the end. The useful part is often what the agent could *not* check. What the
tests are is explained in [The Tools in Plain Words](#the-tools-in-plain-words).

**What the project setup does**: each time the agent wants to stop after a change, Claude Code runs
the script from step 3. If a check fails, the script sends the agent back to work. We saw both sides
of this. At first, our agent wanted to wait for the browser before it had written any of the game.
The script sent it back, and it did everything that needs no browser:

```text
● The browser is still missing, but this failure is only that no tests exist yet, and most of the work needs
  no browser. So I'll carry on with the game logic, unit tests and build.
```

But no work could replace the browser. After three failed attempts the agent may stop, and you are
told:

```text
Stop says: `pnpm run verify` still fails after 3 attempts; Claude stopped anyway.
```

The agent wrote the tests itself. The rules forbid it to weaken them, but nothing enforces that. So
passed tests are a good sign, but not a proof. Play the game, or have somebody look at the tests.

**A setting to change**: the tests are listed under `verify` in the file `package.json`. Ask the
agent to add what matters to you, and it will be checked every time.

## 6. Play, and Ask for Changes

The agent names the file as it sees it, `/workspace/nebula/nebula-raiders.html`. On your computer it
is in the project folder. Open it with a double-click:

| macOS, Linux | Windows |
|---|---|
| `~/projects/nebula/nebula/nebula-raiders.html` | `C:\projects\nebula\nebula\nebula-raiders.html` |

The file needs no internet, so you can also send it to a colleague. Now play, and ask for a change:

```text
When a wave is cleared, show how many of my shots hit.
```

A little more than three minutes later, the change was there and all tests had passed again. Reload
the page in your browser to see it. The report also says what the agent decided on its own:

```text
● After each wave, including boss waves, the game now shows a message like "WAVE 1 CLEARED – 4 OF 26 SHOTS HIT
  – 15%". ...

  How shots are counted
  - Raiders, the UFO and the boss count as hits. Shots into your own bunkers or off the screen count as
    misses.
...
  The pause between waves is now 2.8 seconds instead of 1.4, so there is time to read the message. ...
```

If you want it to count in another way, or a shorter pause, say so. Small changes like this one need
no plan.

**What ccd2 does**: the project in the workspace and the project on your computer are the same
folder, not a copy. So you see each change at once.

**A setting to change**: do you want your own pictures in the game? Put them into a folder
`pictures` next to the project home and add this line. The agent can look at the folder, but cannot
change it. It appears as `/workspace/pictures` at the next start.

```ini
mount=../pictures
```

This game is a single file, so opening it is easy. A web tool with a server is different: it runs
inside the workspace, and your browser must be able to reach it there.
The walkthrough [A Web Application](chess-club.md) shows how.

## 7. Leave and Come Back

Type `/exit` to leave Claude Code, then `exit` to leave the workspace.

**What ccd2 does**: it deletes the container. The game, the settings and the conversation stay. To
go on where you stopped, on any day:

```bash
ccd ~/projects/nebula
ccy --continue          # in the workspace
```

The agent can also delete what it made, so use git or keep a copy of a version you like.

## Behind the Scenes, for Developers

If you do not write software, you can skip this part.

The finished game uses no framework. It is TypeScript and the Canvas of the browser, without a
single package at run time. The nine packages in `package.json` only build and check it.

### The Tools in Plain Words

| Tool | What it is |
|---|---|
| [TypeScript](https://www.typescriptlang.org) | JavaScript with *types*: the code says what kind of value belongs where, and a check finds what does not fit. Browsers do not understand TypeScript, so it is translated to JavaScript in the end |
| [Vite](https://vite.dev) | The build tool. It turns the many source files into what the browser loads. During development, it can also show the page and update it after each change |
| [Vitest](https://vitest.dev) | Runs *unit tests*: small programs that call one part of the code and compare the result with what is expected. Ours need no browser, so they are fast |
| [Playwright](https://playwright.dev) | Operates a real browser like a user: opens the page, presses keys, looks at the result, takes pictures. Usually without a visible window (*headless*) |
| [ESLint](https://eslint.org) | The *linter*. It reads the code without running it, and reports patterns that are known to cause trouble |
| [Prettier](https://prettier.io) | Formats the code, always in the same way. So a comparison of two versions shows only real changes |
| [pnpm](https://pnpm.io) | Downloads the packages of a project, like npm, but stores each one only once on the disk |

`pnpm verify` runs all checks one after the other: types, formatting, linter, unit tests, browser
tests. It stops at the first one that fails.

### Who Chose What

| Choice | Made by | Why |
|---|---|---|
| Strict TypeScript | Example rules | The agent learns of a mistake within seconds, and not from you |
| Canvas, no game engine | Example rules | Less to load and to update. An engine only if the game needs one |
| Vite, with a small plugin for a single file | Rules (Vite), agent (wrote the plugin) | Many source files, but one file to hand out |
| Vitest and Playwright | Example rules | Both are needed: the logic can be right and the page still broken |
| Logic apart from drawing | Example rules | The logic can be tested alone, see below |
| A robot player in the tests | Agent | It plays whole games, so the agent could balance the levels before it saw the game |

### Why a Linter, If There Are Tests?

Because they find different mistakes. A test only finds what somebody thought of, and only in code
that it runs. A linter reads every line, but does not know what the program is supposed to do. This
is what the checks found in our run:

| Found by | Mistake |
|---|---|
| Unit tests | On "hard", up to three raiders should dive at the same time, but in the test there were only two. Some of the tests were wrong too |
| Robot player | The fight against the boss took 3 to 6 minutes, much longer than a normal wave |
| Pictures from the browser | Enemy shots that were hard to see, and raiders that showed through the word PAUSED. For the code, everything was correct |
| Type check and linter | Nothing |

So were the last two useless? No. They answer within seconds, with the line, the reason and often a
solution, and the rules tell the agent to run them after each batch of changes. For an agent, this
is worth even more than for a person, as it writes more code than anybody wants to read line by
line. "Nothing found" is also an answer: you can look for mistakes elsewhere.

But a linter only knows the rules that it was given. One example: the logic of the game must not use
the browser or real random numbers, else the tests cannot repeat a game. Our agent kept to that, but
only because a sentence in the example rules asks for it. ESLint can check it too, so that nobody
forgets it. In your project, ask now and then: "Which of our rules could the linter check?"

The idea is the same in every language, only the names differ. For Python, the `python` profile has
`ruff` (linter) and `mypy` (types). For shell scripts, `shellcheck` is in every profile with Claude
Code. Tell the agent in your rules to use them.

### Why Not One HTML File in One Go?

Structure used to be for the next developer. Now it is also how the agent checks its own work:

- **The game can play itself.** The logic is 1,140 of 2,470 lines, in small modules that know
  nothing of a browser. So a test can play it with a robot player (`bot`), three games up to wave 7
  in about 3 seconds:

  ```ts
  for (let i = 0; i < 15 * 60 * 60 && state.wave < 7; i++) {
    state.lives = 9;
    events.push(...step(state, bot(state)));
    check(state);
    // ...
  }
  ```

  With such a player, the agent also measured how long each wave takes on each level. It made the
  boss weaker and "hard" harder, before anybody had seen the game on a screen. Tests still check
  that the enemies shoot more on "normal" than on "easy", and more on "hard" than on "normal".

- **Bugs can be repeated.** Random numbers come from a seed. The same seed and the same moves give
  the same game.

- **Changes are less risky.** Counting the hits touched 5 of 21 source files. The type check and the
  older tests showed that the rest still worked. Without them, you would have to play the game
  again to find out.

This has a price: 1,070 lines of tests, packages to keep up to date, more time and more tokens. The
agent also offered us one hand-written HTML file, as "Simplest to edit directly". For something that
you use once, that can be the better choice. The structure pays off with the changes that come
later. We did not build the other version, so this is our judgement, not a measurement.

To look around, start with `.claude/ccd2-web.md`, the example rules. The other files are the agent's
work and will have different names in your project, so ask it:

```text
Show me where the rules of the game are, and how you tested them.
```

## Where to Go from Here

Try the same steps with a job of your own: a plan, one correction, a report that you read to the
end. For the project setup, start small: a few rules in `CLAUDE.md`, and one command that checks
everything. Add a rule whenever the agent does something that you do not want to see again.

Then see:

- [How ccd2 Works](../how-it-works.md): what is protected, what is not, and more settings
- [Web Development](../guide.md#web-development): the `web` profile and the example project setup in
  detail
- [Headless Browser](../guide.md#headless-browser-playwright): browsers for tests, and how to remove
  old ones
- [Firewall](../guide.md#firewall-optional) and
  [Other Host Directories](../guide.md#other-host-directories): all details of the settings on this
  page
