<script lang="ts">
	import type { PageProps } from './$types';

	let { data }: PageProps = $props();

	/** Grey for half of the points. The further away from it, the stronger the colour. */
	function colour(share: number): string {
		const strength = Math.abs(share - 0.5) * 200;
		return `color-mix(in oklab, var(${share > 0.5 ? '--strong' : '--weak'}) ${strength}%, var(--equal))`;
	}
</script>

<svelte:head><title>Head-to-head – Chess Club</title></svelte:head>

<h1>Head-to-head</h1>

{#if data.rows.length === 0}
	<p class="card">Nobody has played yet. The table starts with the first game.</p>
{:else}
	<section class="card">
		<p>
			Each row shows how a player did against the players in the columns: wins–draws–losses. The
			best rating comes first. An empty cell: no game against each other.
		</p>
		<div class="legend">
			<span>Lost every game</span>
			<span class="scale"></span>
			<span>Won every game</span>
			<span class="secondary">
				The colour is the share of points: win 1, draw 0.5, loss 0. Grey is half of them.
			</span>
		</div>

		<div class="scroll">
			<table>
				<thead>
					<tr>
						<td></td>
						{#each data.rows as opponent (opponent.id)}
							<th scope="col"><span>{opponent.label}</span></th>
						{/each}
					</tr>
				</thead>
				<tbody>
					{#each data.rows as row (row.id)}
						<tr>
							<th scope="row">{row.label}</th>
							{#each row.cells as cell, i (data.rows[i]?.id)}
								<td style:background-color={cell && colour(cell.share)}>{cell?.text ?? ''}</td>
							{/each}
						</tr>
					{/each}
				</tbody>
			</table>
		</div>
	</section>
{/if}

<style>
	.card {
		/* Blue and red, not green and red: everybody can tell them apart */
		--strong: #5a9bec;
		--weak: #ee7672;
		--equal: #efefef;
	}

	/* With many players wider than the other pages, but never wider than the window */
	section {
		position: relative;
		left: 50%;
		width: max-content;
		min-width: 100%;
		max-width: calc(100vw - 3rem);
		transform: translateX(-50%);
	}

	/* Only the table makes the card wider, not the text above it */
	section > p,
	.legend {
		width: 0;
		min-width: 100%;
	}

	.legend {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 0.25rem 0.6rem;
		margin-bottom: 1rem;
	}

	.scale {
		width: 10rem;
		height: 1rem;
		background: linear-gradient(to right in oklab, var(--weak), var(--equal), var(--strong));
	}

	/* The names stay in sight while the table scrolls. With the space below it, it fits the window. */
	.scroll {
		max-height: calc(100vh - 5rem);
		overflow: auto;
	}

	table {
		width: auto;
		border-collapse: separate;
		border-spacing: 0;
	}

	th,
	td {
		padding: 0.4rem 0.5rem;
		border: none;
	}

	tbody td {
		min-width: 3.75rem;
		/* Lead from the names to the cell, also past empty cells */
		border-right: 1px solid var(--line);
		border-bottom: 1px solid var(--line);
		text-align: center;
		white-space: nowrap;
		font-variant-numeric: tabular-nums;
	}

	th,
	thead td {
		position: sticky;
		background: var(--surface);
		color: inherit;
	}

	thead > tr > * {
		top: 0;
		z-index: 1;
		vertical-align: bottom;
	}

	thead td,
	tbody th {
		left: 0;
		border-right: 1px solid var(--line);
	}

	thead > tr > *,
	tbody th {
		border-bottom: 1px solid var(--line);
	}

	thead td {
		z-index: 2;
	}

	tbody th {
		min-width: 8rem;
		max-width: 14rem;
		overflow-wrap: anywhere;
	}

	/* Upright, so that a long name does not make its column wide */
	thead span {
		display: block;
		max-height: 11rem;
		margin: 0 auto;
		writing-mode: vertical-rl;
		transform: rotate(180deg);
		overflow-wrap: anywhere;
	}
</style>
