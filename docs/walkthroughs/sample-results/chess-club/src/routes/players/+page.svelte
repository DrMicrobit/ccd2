<script lang="ts">
	import { untrack } from 'svelte';
	import { fromAction } from 'svelte/attachments';
	import { enhance } from '$app/forms';
	import type { PageProps } from './$types';

	type Submit = NonNullable<Parameters<typeof enhance>[1]>;

	let { data, form }: PageProps = $props();

	const noPlayer = { name: '', kind: 'member' };
	let typed = $state(
		untrack(() => form?.name !== undefined && { name: form.name, kind: form.kind }) || noPlayer
	);

	const add: Submit = () => {
		return async ({ result, update }) => {
			await update({ reset: false });
			if (result.type === 'success') typed = noPlayer;
		};
	};
</script>

<svelte:head><title>Players – Chess Club</title></svelte:head>

<h1>Players</h1>

<div class="columns">
	<section class="card">
		{#if form?.changed}<p class="done" role="status">{form.changed}</p>{/if}
		{#if form?.memberMessage}<p class="error" role="alert">{form.memberMessage}</p>{/if}
		{#if data.players.length === 0}
			<p>There are no players yet. Add the first one.</p>
		{:else}
			<table>
				<thead>
					<tr>
						<th scope="col">Name</th>
						<th scope="col">Member or guest</th>
						<th scope="col" class="number">Rating</th>
					</tr>
				</thead>
				<tbody>
					{#each data.players as player (player.id)}
						<tr>
							<th scope="row">{player.name}</th>
							<td>
								{#if player.isMember}
									Member
								{:else}
									<form
										class="guest"
										method="POST"
										action="?/makeMember"
										{@attach fromAction(enhance)}
									>
										Guest
										<input type="hidden" name="playerId" value={player.id} />
										<button class="quiet" aria-label="Make {player.name} a member">
											Make a member
										</button>
									</form>
								{/if}
							</td>
							<td class="number">{player.rating}</td>
						</tr>
					{/each}
				</tbody>
			</table>
		{/if}
	</section>

	<section class="card">
		<h2>Add a player</h2>
		<form
			class="stacked"
			method="POST"
			action="?/addPlayer"
			{@attach fromAction(enhance, () => add)}
		>
			{#if form?.addMessage}<p class="error" role="alert">{form.addMessage}</p>{/if}
			{#if form?.added}<p class="done" role="status">{form.added}</p>{/if}
			<div class="field">
				<label for="name">Name</label>
				<input id="name" name="name" autocomplete="off" bind:value={typed.name} />
			</div>
			<fieldset>
				<legend>Member or guest</legend>
				<label>
					<input type="radio" name="kind" value="member" bind:group={typed.kind} />
					Member
				</label>
				<label>
					<input type="radio" name="kind" value="guest" bind:group={typed.kind} />
					Guest
				</label>
			</fieldset>
			<button>Add player</button>
		</form>
	</section>
</div>

<style>
	.columns {
		display: grid;
		gap: 1.5rem;
		align-items: start;
	}

	@media (min-width: 50rem) {
		.columns {
			grid-template-columns: 3fr 2fr;
		}
	}

	.guest {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 0.25rem 0.75rem;
	}

	.guest button {
		padding: 0.1rem 0.6rem;
		font-size: 0.9rem;
	}
</style>
