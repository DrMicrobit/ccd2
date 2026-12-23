<script lang="ts">
	import { resolve } from '$app/paths';
	import { tableRows } from '#lib/chart.ts';
	import { formatDay } from '#lib/day.ts';
	import RatingChart from '#lib/RatingChart.svelte';
	import type { PageProps } from './$types';

	let { data }: PageProps = $props();

	const rows = $derived(tableRows(data.lines));
	const everybody = $derived(data.players.map(({ id }) => `player=${id}`).join('&'));
</script>

<svelte:head><title>Chart – Chess Club</title></svelte:head>

<h1>Chart</h1>

{#if data.players.length === 0}
	<p class="card">There are no players yet. <a href={resolve('/players')}>Add players</a> first.</p>
{:else}
	<!-- The choice is in the address, so it can be bookmarked and stays when the page is loaded again -->
	<form
		class="card"
		data-sveltekit-keepfocus
		data-sveltekit-noscroll
		data-sveltekit-replacestate
		onchange={(event) => event.currentTarget.requestSubmit()}
	>
		<fieldset>
			<legend>Players</legend>
			{#each data.players as player (player.id)}
				<label>
					<input
						type="checkbox"
						name="player"
						value={player.id}
						checked={data.chosenIds.includes(player.id)}
					/>
					{player.label}
				</label>
			{/each}
		</fieldset>
		<noscript><button>Show</button></noscript>
		<p class="secondary">
			Choose <a href={resolve(`/chart?${everybody}`)}>everybody</a> or
			<a href={resolve('/chart')}>nobody</a>.
		</p>
	</form>

	<section class="card">
		{#if data.chosenIds.length === 0}
			<p>Choose one or more players to see how their ratings changed.</p>
		{/if}
		{#if data.withoutGame.length > 0}
			<p>Without a game so far: {data.withoutGame.join(', ')}.</p>
		{/if}
		{#if data.lines.length > 0}
			<RatingChart lines={data.lines} firstDay={data.firstDay} today={data.today} />
		{/if}
	</section>

	{#if data.lines.length > 0}
		<section class="card table">
			<h2>Ratings by day</h2>
			<p class="secondary">
				The rating after the last game of each day. No value: the player did not play on that day.
			</p>
			<table>
				<thead>
					<tr>
						<th scope="col">Date</th>
						{#each data.lines as line (line.playerId)}
							<th scope="col" class="number">{line.name}</th>
						{/each}
					</tr>
				</thead>
				<tbody>
					{#each rows as row (row.date)}
						<tr>
							<th scope="row">{formatDay(row.date)}</th>
							{#each row.ratings as rating, i (data.lines[i]?.playerId)}
								<td class="number">{rating ?? ''}</td>
							{/each}
						</tr>
					{/each}
				</tbody>
			</table>
		</section>
	{/if}
{/if}

<style>
	.card + .card {
		margin-top: 1.5rem;
	}

	.table {
		overflow-x: auto;
	}

	tbody th {
		white-space: nowrap;
	}
</style>
