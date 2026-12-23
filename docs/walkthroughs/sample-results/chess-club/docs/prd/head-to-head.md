# PRD: Head-to-Head

Source: `ticket.md`, 2026-12-23

## Problem

Ben says he always loses against Carla, and nobody can check it. The ranking shows who is strong
overall, but not who is strong against whom.

## What Users Can Do

1. See at once who is strong against whom: a coloured table on its own page, everybody against
   everybody.
2. Look up how two players did against each other: how many games were won, drawn and lost.

## Rules

- Every player who has played at least one game has a row and a column, members and guests. Guests
  are marked as guests.
- A cell shows the head-to-head of the player in the row against the player in the column: wins,
  draws and losses, in this order.
- The colour follows the share of points that the player in the row got: points ÷ number of games.
  A win is 1 point, a draw 0.5, a loss 0. Above 50% is one colour, below 50% another one, and both
  get stronger with the distance from 50%. Exactly 50% is neutral.
- A pair has its full colour from the first game. The numbers show how few games it was.
- A pair that has never played has an empty cell without colour, which looks different from 50%.
  So does the cell of a player against themselves.
- All games count, from the first one until today.

Example: Ben and Carla have played 6 games. Ben won 1, 1 was a draw, and Carla won 4.

| Row | Column | Cell | Points | Share | Colour |
|---|---|---|---|---|---|
| Ben | Carla | 1–1–4 | 1.5 of 6 | 25% | weak |
| Carla | Ben | 4–1–1 | 4.5 of 6 | 75% | strong |

If Ben really always lost, his cell would be 0–0–6.

## Not Included

- The table on the ranking page: it is too wide to fit beside the ranking and the form.
- A choice of players or of a period of time.
- The list of the single games behind a cell.
- Statistics about White and Black.
- A comparison with what the ratings would predict. Losing often against a much stronger player
  looks weak, even if it was expected.

## Done When

- [x] The page can be opened from the menu.
- [x] The games in the example give exactly the two cells in the example.
- [x] The two cells of a pair always mirror each other: the wins of one are the losses of the other.
- [x] A guest who has played is in the table and marked. A player without a game is not.
- [x] A pair that has never played can be told apart from a pair with 50%.
- [x] After a game is entered or the latest game is deleted, the table is right again.
- [x] With 15 players, the names of the row and the column of each cell can still be seen.
- [x] Without any game, the page says so instead of showing an empty table.

## Assumptions

- The page and the numbers are called "head-to-head", the usual word in sports.
- Rows and columns are sorted by rating, best first, guests among the members. Surprises, such as a
  weaker player who beats a stronger one, then stand out.
- The page explains the colours and the order of the three numbers.
- The two colours can also be told apart by people who cannot tell red from green.
- The share itself is not shown as a number, only as the colour.
