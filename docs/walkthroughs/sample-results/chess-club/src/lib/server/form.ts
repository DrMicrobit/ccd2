/** The text of a form field, or an empty text if the browser did not send it. */
export function fieldText(data: FormData, field: string): string {
	const value = data.get(field);
	return typeof value === 'string' ? value : '';
}
