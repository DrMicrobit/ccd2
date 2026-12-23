<script lang="ts">
	import { untrack } from 'svelte';
	import { fromAction } from 'svelte/attachments';
	import { enhance } from '$app/forms';
	import { refreshAll } from '$app/navigation';
	import { resolve } from '$app/paths';
	import { formatDay } from '#lib/day.ts';
	import { formatRatingChange, RESULT_LABELS, RESULTS } from '#lib/rating.ts';
	import type { PageProps } from './$types';

	type Submit = NonNullable<Parameters<typeof enhance>[1]>;

	let { data, form }: PageProps = $props();

	// The date is undefined until the user changes it, and then the form shows today
	const noGame = { whiteId: '', blackId: '', result: '', date: undefined };
	let typed: { whiteId: string; blackId: string; result: string; date: string | undefined } =
		$state(untrack(() => form?.typed) ?? noGame);

	// A second click must not enter the game twice
	let isEntering = $state(false);

	const enterOnce: Submit = () => {
		isEntering = true;
		return async ({ result, update }) => {
			await update({ reset: false });
			if (result.type === 'success') typed = noGame;
			isEntering = false;
		};
	};

	const confirmDeletion: Submit = ({ cancel }) => {
		const game = data.latestGame;
		if (game && !confirm(`Delete the latest game, ${game.white} against ${game.black}?`)) cancel();
	};
</script>

<!-- The page may have been open since last Thursday: gets the ranking and the date of today -->
<svelte:window onfocus={() => void refreshAll()} />

<svelte:head><title>Ranking – Chess Club</title></svelte:head>

<h1>Ranking</h1>

<div class="columns">
	<section class="card">
		{#if data.ranking.length === 0}
			<p>No member has played yet. The ranking starts with the first game.</p>
		{:else}
			<table>
				<thead>
					<tr>
						<th scope="col" class="number place">Place</th>
						<th scope="col">Member</th>
						<th scope="col" class="number">Rating</th>
					</tr>
				</thead>
				<tbody>
					{#each data.ranking as member (member.id)}
						<tr>
							<td class="number place">{member.place}</td>
							<th scope="row">{member.name}</th>
							<td class="number">{member.rating}</td>
						</tr>
					{/each}
				</tbody>
			</table>
		{/if}
	</section>

	<div class="side">
		<section class="card">
			<h2>Enter a game</h2>
			{#if data.players.length < 2}
				<p>A game needs two players. <a href={resolve('/players')}>Add players</a> first.</p>
			{:else}
				<form
					class="stacked"
					method="POST"
					action="?/enterGame"
					{@attach fromAction(enhance, () => enterOnce)}
				>
					{#if form?.enterMessage}<p class="error" role="alert">{form.enterMessage}</p>{/if}
					{#if form?.entered}
						<p class="done" role="status">
							The game was entered. New ratings:
							{#each [form.entered.white, form.entered.black] as player (player.name)}
								<br />{player.name}
								{player.rating} ({formatRatingChange(player.ratingChange)})
							{/each}
						</p>
					{/if}
					<div class="field">
						<label for="white">White</label>
						<select id="white" name="whiteId" bind:value={typed.whiteId}>
							<option value="">Choose a player</option>
							{#each data.players as player (player.id)}
								<option value={String(player.id)}>{player.label}</option>
							{/each}
						</select>
					</div>
					<div class="field">
						<label for="black">Black</label>
						<select id="black" name="blackId" bind:value={typed.blackId}>
							<option value="">Choose a player</option>
							{#each data.players as player (player.id)}
								<option value={String(player.id)}>{player.label}</option>
							{/each}
						</select>
					</div>
					<fieldset>
						<legend>Result</legend>
						{#each RESULTS as result (result)}
							<label>
								<input type="radio" name="result" value={result} bind:group={typed.result} />
								{RESULT_LABELS[result]}
							</label>
						{/each}
					</fieldset>
					<div class="field">
						<label for="date">Date</label>
						<input
							id="date"
							type="date"
							name="date"
							bind:value={() => typed.date ?? data.today, (date) => (typed.date = date)}
							min={data.latestGame?.date}
							max={data.today}
						/>
					</div>
					<button disabled={isEntering}>Enter game</button>
				</form>
			{/if}
		</section>

		{#if data.latestGame || form?.deleteMessage || form?.deleted}
			<section class="card">
				<h2>Latest game</h2>
				{#if form?.deleteMessage}<p class="error" role="alert">{form.deleteMessage}</p>{/if}
				{#if form?.deleted}
					<p class="done" role="status">
						The game was deleted. Both ratings are what they were before it.
					</p>
				{/if}
				{#if data.latestGame}
					<p>
						{data.latestGame.white} (White) against {data.latestGame.black} (Black)<br />
						<strong>{RESULT_LABELS[data.latestGame.result]}</strong>, {formatDay(
							data.latestGame.date
						)}
					</p>
					<form
						method="POST"
						action="?/deleteLatestGame"
						{@attach fromAction(enhance, () => confirmDeletion)}
					>
						<input type="hidden" name="gameId" value={data.latestGame.id} />
						<button class="quiet">Delete latest game</button>
					</form>
				{:else}
					<p>There is no game.</p>
				{/if}
			</section>
		{/if}
	</div>
</div>

<style>
	.columns,
	.side {
		display: grid;
		gap: 1.5rem;
		align-items: start;
	}

	@media (min-width: 50rem) {
		.columns {
			grid-template-columns: 3fr 2fr;
		}
	}

	.place {
		width: 4rem;
	}
</style>
