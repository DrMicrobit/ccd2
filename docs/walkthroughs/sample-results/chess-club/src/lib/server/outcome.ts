/** What came out of a request of the user: it worked, or a message says what to do. */
export type Outcome<T> = { ok: true; value: T } | { ok: false; message: string };

export function refused(message: string): { ok: false; message: string } {
	return { ok: false, message };
}
