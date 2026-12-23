# Writing Documentation

For everyone who writes or changes a Markdown file of ccd2, people as well as agents. The rules that
also apply when only code changes (current state only, ADRs, new options) are in
[`AGENTS.md`](../../AGENTS.md#documentation-rules).

## Readers and Language

- **Main readers**: IT professionals, seasoned or not. They may know chat assistants, but had little
  time to get into AI agents that work almost on their own.
- **Take away two worries**: that installing is much work, and that ccd2 is complicated to
  understand.
- **Language**: down to earth, no jargon. Concepts close to ELI5, technical parts in Simplified
  Technical English.
- Never promise more safety than there is.

## What Goes Where

Each fact lives in one document; the others link to it.

| Where | For |
|---|---|
| `docs/` (except `TODO.md`), `docs/walkthroughs/` | Users |
| `docs/admin/` | Those who prepare ccd2 for a company or team |
| `docs/maintainer/`, `docs/architecture/`, `docs/adr/` | Those who work on ccd2 itself |

- `docs/README.md` and `docs/walkthroughs/README.md` are brief overviews without facts of their own:
  add a line there for a new directory, user page or walkthrough.
- Company setup (gateway, proxy, certificates, site packages) goes to `docs/admin/`. The pages for
  users only say what a user sees or must do, in a few sentences with a link.
- `docs/TODO.md` has open work only, no rules and no list of what is done.
- After adding or moving a page, update "Where to Look" in `AGENTS.md`.

## README and How It Works

- `README.md` and `docs/how-it-works.md` are for the main readers: benefit first, plain words,
  explain each term, no internals.
- The README opens with the reader's backlog, then says why the agent can work alone.
- The README shows only the easy install. The pages for macOS, Linux and Windows also show the
  manual one.
- There is one picture for the concepts, the contractor in a room, and only in `how-it-works.md`.

## Walkthroughs

`docs/walkthroughs/` has all walkthroughs with their pictures, samples and skills. New ones are for
the main readers and are built like [web-game.md](../walkthroughs/web-game.md).
[quickdemo.md](../walkthroughs/quickdemo.md) is for absolute beginners and stays as it is.

- **Real runs only**: never invent output. Name the system, date, model and Claude Code version of
  the run. Output of Windows and macOS must come from a real computer.
- **Where to run them**: needs podman, e.g. in the profile `ccd2dev`, started with `--firewall off`:
  the `home` firewall blocks what the `web` image needs.
- **"What ccd2 does"** is only for what ccd2 itself does; rules, hooks and checks are "what the
  project setup does". Only `web` has an example setup to copy, so each walkthrough must show its
  own, or say that the job needs none.
- **Pictures**: `docs/walkthroughs/images/`, below 100 KB each.
- **Sample results**: a result that is useful to readers goes to
  `docs/walkthroughs/sample-results/<walkthrough>/` (`web-game` for `web-game.md`): small, as the
  agent built it, and checked for personal data, internal hosts and paths. It is a sample, so it is
  not maintained. A whole project is possible too, as in `chess-club/`: only what is in its git,
  without `.claude/` and `CLAUDE.md`, which an agent working on ccd2 could take for its own.
- **Sample skills**: `docs/walkthroughs/sample-skills/` has skills for users to copy into their
  projects. They are maintained: small, for any project of their kind, and without references to
  ccd2 or to a walkthrough.

## Names That Files Refer To

Scripts, messages and example files name pages and sections of the documentation. Before you move or
rename one, search for it, with both kinds of slashes (the Windows scripts use `docs\`):

```bash
git grep -nE 'docs[/\\]|README' -- bin lib site.examples '*easyinstall*'
```

If a section moves to another page, keep a short one with a link in its old place. The rest of the
documentation has links too: `git grep` the file name and the anchor.

Some names are in [fingerprinted directories](../../AGENTS.md#rules-for-code), so changing the
reference would rebuild images. Keep these:

- `README.md`: the sections "Customising" and "Skipping Permission Prompts" (conf files of cores,
  kits and profiles)
- `docs/windows.md` and `docs/macos.md`: both paths, each with a pointer to offline preparation
  (`lib/kits/powershell/install.sh`)

Keep `docs/adr/` too: many comments name it.
