# PRD: Club Ranking

Source: `notes.md`, 2026-12-23

## Problem

The club plays every Thursday and writes the results on a paper list. Nobody can tell from it who
is the best player right now, or how a player has developed.

## What Users Can Do

1. Enter a game: who played White, who played Black, the result and the date.
2. See the ranking: all members who have played, with their current rating, best first.
3. Compare in a line chart how the ratings of several players changed, from the first game until
   today. The user chooses the players.
4. Delete the latest game if it was entered wrongly, and enter it again.
5. Add a player as a member or a guest, and make a guest a member later.
6. Try everything out with example data that has invented names.

## Rules

- Every game counts on its own. Three games in one evening are entered as three games.
- The result is "White wins", "Black wins" or "draw".
- White and Black must be two different players.
- Every player starts with a rating of 1200, guests too.
- Every game changes the ratings of both players, also a game against a guest. What one player
  gains, the other one loses.
- The change follows the Elo formula: 20 × (points − expected points), rounded to a whole number.
  A win is 1 point, a draw 0.5, a loss 0. The expected points are
  1 / (1 + 10^((opponent's rating − own rating) / 400)).
- Who played White is recorded, but does not affect the rating.
- A member is in the ranking after their first game. Guests are not in the ranking. A guest who
  becomes a member keeps the rating and the games.
- Deleting the latest game sets both ratings back to what they were before it.

Example: Player A has 1300, player B has 1200. A is expected to get 0.64 points, B 0.36.

| Result | A | B |
|---|---|---|
| A wins | 1307 (+7) | 1193 (−7) |
| Draw | 1297 (−3) | 1203 (+3) |
| B wins | 1287 (−13) | 1213 (+13) |

## Not Included

- Tournaments (maybe later).
- Login, and use from other devices: it runs only on the laptop in the club room.
- Seasons: ratings never start again, and the chart always shows all games.
- Changing or deleting older games. An error that is noticed too late stays.
- Statistics about White and Black.
- Import of the paper list or the old Excel sheet.
- Renaming or removing players.

## Done When

- [x] A game that was entered appears in the ratings of both players and in the ranking at once.
- [x] The three results in the example above give exactly those ratings.
- [x] A game of a player against themselves is refused with a clear message.
- [x] A member without a game does not appear in the ranking.
- [x] A guest who has played does not appear in the ranking, but does after becoming a member, with
      the same rating.
- [x] After deleting the latest game, ratings, ranking and chart are as they were before it.
- [x] An older game cannot be deleted.
- [x] The chart shows several chosen players at once, on the same dates, and it is clear which line
      belongs to whom. A single player works too.
- [x] Each line has one value for each day on which the player played, and the last one is the
      current rating.
- [x] The example data contains wins, draws and a guest, but no real names, and never mixes with
      real games.

## Assumptions

- The number is called "rating", not "score" as in the notes, because "score" could also mean the
  result of a game.
- Everybody starts with 1200. The notes say "I think".
- The factor in the formula is 20 for everybody, the usual value for real chess players. Special
  factors for new or very strong players are left out.
- When the latest game is deleted, the one before it becomes the latest and can be deleted too.
- The date is today unless changed. It cannot be in the future or before the date of the latest
  game, so games are always in the right order.
- Members with equal ratings share a place in the ranking.
- Every player can be chosen for the chart, guests included, and there is no limit to how many.
- The chart shows one value per day, the rating after the last game of that day, not one per game.
  This way the lines of players with different numbers of games can be compared by date.
- Places after a shared one are left out: 1, 2, 2, 4.
- Each name exists only once, whatever its upper and lower case, so that it is clear in the chart
  whose line it is.
- The example data is a second application with its own command, address and database file. It is
  made anew at each start.
- The user confirms before the latest game is deleted.
- On a day without a game, a line has no dot. It does not start with a dot at 1200 either.
