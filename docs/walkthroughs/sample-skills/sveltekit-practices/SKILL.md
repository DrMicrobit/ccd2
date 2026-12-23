---
name: sveltekit-practices
description: Good practices for SvelteKit applications with Drizzle and SQLite. Use it when planning,
  writing or reviewing server code, forms, database access or tests in this project.
---

# Good Practices for SvelteKit with a Database

These add to the project's rules in `CLAUDE.md`. If they contradict each other, `CLAUDE.md` wins.

## 1. Calculations Know Nothing of the Database

Put each rule of the subject into a plain function in `src/lib/`, without database, request or
clock. Pass in what it needs. Then a test can check it with numbers that were calculated by hand.

```ts
export function totalPrice(net: number, vatPercent: number): number {
	return Math.round(net * (1 + vatPercent / 100));
}
```

## 2. The Server Checks Every Input

Checks in the browser are a help for the user, not a protection. A form action checks everything
again, and returns the problem with what the user typed, so that nothing has to be typed twice.

```ts
const name = String(data.get('name') ?? '').trim();
if (name === '') return fail(400, { name, message: 'Please enter a name.' });
```

A message says what to do. It never shows an error text of the database. An unexpected error is not
caught just to hide it: let it reach the server's log.

## 3. What Belongs Together Is Saved Together

If one action changes several rows, use one transaction. Read the values that the change depends on
inside it too.

```ts
await db.transaction(async (tx) => {
	await tx.insert(payment).values(newPayment);
	await tx.update(invoice).set({ paid: true }).where(eq(invoice.id, newPayment.invoiceId));
});
```

## 4. The Database Protects Itself

Write rules that must always hold into the schema: `notNull()`, `unique()`, `references()`,
`check()`. SQLite checks references only if `PRAGMA foreign_keys` is on, so have a test for it.

## 5. Tests Never Touch the Development Database

The user may be looking at that data while the tests run. Each test run creates its own database
file from the migrations and fills it itself. For Playwright, set `DATABASE_URL` under
`webServer.env`, and do not reuse a running server.

## 6. Pages Get Finished Data

`load` on the server reads the data and returns what the page shows, no more. Avoid one query for
each row of a list. Components draw, they do not calculate rules of the subject.

## Before You Finish

- [ ] Each rule of the subject has a test with numbers calculated by hand.
- [ ] Each form has a test with wrong input.
- [ ] The development database is the same before and after `pnpm verify`.
- [ ] Names in code, database and screen are those of `GLOSSARY.md`.
