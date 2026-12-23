---
name: glossary
description: Keeps GLOSSARY.md, the words of this project and what they mean, so that people and
  agents mean the same thing. Use it when a new term for something in the project's subject turns
  up, when one word is used for two things or two words for one thing, and before naming database
  tables, types, functions or labels on the screen.
argument-hint: "[file to check]"
---

# Glossary

`GLOSSARY.md`, in the top directory of the project, is the only place that defines the words of
this project. Everybody uses them: people, agents, the documents, the code, the database and the
screen.

## Before You Name Something

Read `GLOSSARY.md`. If there is a word for it, use exactly that word. If there is none, and the
thing belongs to the subject of the project, add it.

## When You Check a File or the Project

1. Collect the words for the things that the project is about. If a file is given, start there.
2. Look for conflicts:
   - one word for two things
   - two words for one thing
   - a word that is used differently from `GLOSSARY.md`
3. Show the user each conflict with the places where you found it. Propose one word for each thing
   and let the user decide. Never decide a conflict silently.
4. Write the result to `GLOSSARY.md`. Then correct the project's documents. Leave rough notes as
   they are. Change names in existing code only if the user agrees.

## Format

One table, sorted by term:

```markdown
# Glossary

| Term | Meaning | Do not use |
|---|---|---|
| **Invoice** | A request for payment that was sent to a customer. A draft is not an invoice. | bill |
```

- **Meaning**: one or two sentences that a new colleague understands. Say what it is not, if people
  could mix it up.
- **Do not use**: words that people also say for it, or that mean something else here.
- Only words of the subject. No general technical terms, no names of files or functions.
- Keep it short. A word that nobody could misunderstand does not need an entry.
