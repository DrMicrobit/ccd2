/** The name of a player as the user reads it wherever members and guests are mixed. */
export function playerLabel({ name, isMember }: { name: string; isMember: boolean }): string {
	return isMember ? name : `${name} (guest)`;
}
