<script lang="ts">
	import {
		Chart,
		Legend,
		LinearScale,
		LineController,
		LineElement,
		PointElement,
		Tooltip
	} from 'chart.js';
	import { dateTicks, lineLook, type PlayerLine } from './chart';
	import { dayFromNumber, dayNumber, formatDay } from './day';

	interface Props {
		lines: PlayerLine[];
		/** The date axis goes from the day of the first game... */
		firstDay: string;
		/** ...until today. */
		today: string;
	}

	let { lines, firstDay, today }: Props = $props();

	Chart.register(LineController, LineElement, PointElement, LinearScale, Tooltip, Legend);

	const TEXT = '#5a625e';
	const GRID = '#e6e9e7';
	const SURFACE = '#ffffff';

	const dateLabel = (day: number) => formatDay(dayFromNumber(day));

	function draw(canvas: HTMLCanvasElement) {
		const first = dayNumber(firstDay);
		const last = dayNumber(today);
		const ticks = dateTicks(first, last);
		// Room for the dots at both ends
		const margin = Math.max(0.5, (last - first) * 0.02);
		Chart.defaults.font.family = getComputedStyle(canvas).fontFamily;
		Chart.defaults.font.size = 13;
		Chart.defaults.color = TEXT;

		const chart = new Chart(canvas, {
			type: 'line',
			data: {
				datasets: lines.map(({ playerId, name, days }) => {
					const { colour, dot, dash } = lineLook(playerId);
					return {
						label: name,
						data: days.map(({ date, rating }) => ({ x: dayNumber(date), y: rating })),
						borderColor: colour,
						backgroundColor: colour,
						borderWidth: 2,
						borderDash: dash,
						borderJoinStyle: 'round' as const,
						pointStyle: dot,
						// A triangle covers less than the other dots of the same radius
						pointRadius: dot === 'triangle' ? 7 : 5,
						pointHoverRadius: dot === 'triangle' ? 9 : 7,
						pointBorderColor: SURFACE,
						pointHoverBorderColor: SURFACE,
						pointBorderWidth: 1
					};
				})
			},
			options: {
				animation: false,
				maintainAspectRatio: false,
				// The pointer only has to be near a day, and all players of that day are shown
				interaction: { mode: 'nearest', axis: 'x', intersect: false },
				scales: {
					x: {
						type: 'linear',
						min: first - margin,
						max: last + margin,
						grid: { display: false },
						afterBuildTicks: (axis) => {
							axis.ticks = ticks.map((value) => ({ value }));
						},
						ticks: {
							autoSkip: false,
							maxRotation: 0,
							callback: (value) => dateLabel(Number(value))
						}
					},
					y: {
						title: { display: true, text: 'Rating' },
						grace: '5%',
						grid: { color: GRID },
						ticks: { precision: 0, callback: (value) => String(value) }
					}
				},
				plugins: {
					legend: {
						position: 'top',
						align: 'start',
						labels: { usePointStyle: true, boxWidth: 9, boxHeight: 9, padding: 16 },
						// A click must not hide a line: the choice is made above the chart
						onClick: () => undefined
					},
					tooltip: {
						usePointStyle: true,
						itemSort: (a, b) => (b.parsed.y ?? 0) - (a.parsed.y ?? 0),
						callbacks: {
							title: ([item]) => (item ? dateLabel(item.parsed.x ?? 0) : ''),
							label: (item) => ` ${item.parsed.y}  ${item.dataset.label}`
						}
					}
				}
			}
		});
		return () => chart.destroy();
	}
</script>

<div
	role="img"
	aria-label="Line chart of the ratings of {lines.map(({ name }) => name).join(', ')}"
>
	<canvas {@attach draw}></canvas>
</div>

<style>
	div {
		position: relative;
		height: 28rem;
	}
</style>
