<script lang="ts">
	import { resolve } from '$app/paths';
	import { page } from '$app/state';
	import favicon from '#lib/assets/favicon.svg';
	import './layout.css';
	import type { LayoutProps } from './$types';

	let { data, children }: LayoutProps = $props();
</script>

<svelte:head>
	<link rel="icon" href={favicon} />
</svelte:head>

{#if data.isExampleData}
	<p class="banner">
		<strong>Example data.</strong> These players and games are invented. Nothing you enter here is kept.
	</p>
{/if}

<header>
	<span class="club">Chess Club</span>
	<nav>
		{#each [['/', 'Ranking'], ['/chart', 'Chart'], ['/head-to-head', 'Head-to-head'], ['/players', 'Players']] as const as [path, label] (path)}
			<a
				href={resolve(path)}
				aria-current={page.url.pathname === resolve(path) ? 'page' : undefined}
			>
				{label}
			</a>
		{/each}
	</nav>
</header>

<main>
	{@render children()}
</main>

<style>
	.banner {
		margin: 0;
		padding: 0.6rem 1.5rem;
		background: #fff0c2;
		border-bottom: 1px solid #e3c565;
	}

	header {
		display: flex;
		flex-wrap: wrap;
		align-items: baseline;
		gap: 0.5rem 2rem;
		padding: 1rem 1.5rem;
		background: var(--accent);
		color: white;
	}

	.club {
		font-size: 1.15rem;
		font-weight: 700;
	}

	nav {
		display: flex;
		gap: 1.5rem;
	}

	nav a {
		color: white;
		text-decoration: none;
		padding-bottom: 0.15rem;
		border-bottom: 2px solid transparent;
	}

	nav a:hover,
	nav a[aria-current] {
		border-bottom-color: white;
	}

	main {
		max-width: 64rem;
		margin: 0 auto;
		padding: 1.5rem;
	}
</style>
