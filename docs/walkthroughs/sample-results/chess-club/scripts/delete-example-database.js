// Run by "pnpm dev:example", so that the example data is new at each start. The name of the file is
// fixed: this script can never delete the real games.
import { rmSync } from 'node:fs';
import { createServer } from 'node:net';
import path from 'node:path';

const PORT = 5174;

const probe = createServer();
probe.once('error', () => {
	console.error(`Port ${PORT} is in use. Is "pnpm dev:example" running already?`);
	process.exit(1);
});
probe.listen(PORT, '0.0.0.0', () => {
	probe.close();
	for (const ending of ['', '-journal', '-wal', '-shm']) {
		rmSync(path.join(import.meta.dirname, '..', `example.db${ending}`), { force: true });
	}
});
