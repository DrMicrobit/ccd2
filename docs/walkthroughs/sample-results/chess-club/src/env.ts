import { defineEnvVars } from '@sveltejs/kit/env';

export const variables = defineEnvVars({
	DATABASE_URL: { description: 'The database file, for example "file:chess-club.db".' },
	EXAMPLE_DATA: {
		description:
			'Set to "true" to fill an empty database with example data and to say so on every page.',
		schema: (value) => value === 'true'
	}
});
