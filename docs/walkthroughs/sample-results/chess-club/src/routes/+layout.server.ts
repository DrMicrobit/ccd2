import { EXAMPLE_DATA } from '$app/env/private';
import type { LayoutServerLoad } from './$types';

export const load: LayoutServerLoad = () => ({ isExampleData: EXAMPLE_DATA });
