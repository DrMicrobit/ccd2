---
name: notes-to-prd
description: Turns a file with rough notes about a project, a feature or a ticket into a short PRD
  (product requirements document) that Claude Code can plan from.
argument-hint: <notes file>
disable-model-invocation: true
---

# From Notes to a PRD

Turn the notes in `$ARGUMENTS` into a PRD of about one page. The PRD says **what** is wanted and
**why**. How to build it is decided later, in the plan. If no file is given, ask for it.

## Steps

1. Read the notes. Read `GLOSSARY.md`, older PRDs in `docs/prd/` and the code, as far as they exist.
2. Look for gaps: contradictions, words with two meanings, and decisions that change what gets
   built. Do not ask about what the notes or the code already answer.
3. Ask the user about the gaps that matter, at most five questions, all in one go, each with a
   recommended answer. Decide small things yourself and list them under "Assumptions".
4. Write `docs/prd/<short-name>.md` with the template below. Do not change the notes.
5. Show the user the assumptions and what is not included. Then stop: write no plan and no code.

## Template

```markdown
# PRD: <name>

Source: <notes file>, <date>

## Problem

Who has which problem today? Two or three sentences.

## What Users Can Do

1. <One sentence for each ability, in the order of importance.>

## Rules

<Calculations, limits and special cases, with an example that has real numbers.>

## Not Included

- <What somebody could expect, but will not get.>

## Done When

- [ ] <Something that a person or a test can check.>

## Assumptions

- <Decided without asking. The user can object.>
```

## Rules for the Text

- Every wish in the notes ends up in the PRD: as an ability, a rule, or under "Not Included".
- No wishes of your own. A good idea that is not in the notes goes under "Not Included".
- For a ticket, describe only the change, and leave out sections that would be empty.
- Name a framework, a table or a file only if the notes ask for it.
