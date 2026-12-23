import { rmSync } from 'node:fs';

export default function deleteTestDatabases() {
	const directory = process.env.E2E_DIRECTORY;
	if (directory) rmSync(directory, { recursive: true, force: true });
}
