// Relative dates as iOS writes them (`Date.formatted(.relative(presentation: .numeric))`): the largest whole unit.

const units: [Intl.RelativeTimeFormatUnit, number][] = [
  ["year", 365 * 86_400],
  ["month", 30 * 86_400],
  ["week", 7 * 86_400],
  ["day", 86_400],
  ["hour", 3_600],
  ["minute", 60],
  ["second", 1],
];

const formatter = new Intl.RelativeTimeFormat("en", { numeric: "always" });

/** "in 23 hours", "in 5 minutes", "2 minutes ago". */
export function relative(date: Date, now: Date): string {
  const seconds = (date.getTime() - now.getTime()) / 1000;
  for (const [unit, size] of units) {
    const value = Math.trunc(seconds / size);
    if (value !== 0) return formatter.format(value, unit);
  }
  return formatter.format(0, "second");
}

/** All caught up's subtitle (spec 001). */
export function nextDueText(nextDue: string, now: Date): string {
  return `Next card ${relative(new Date(nextDue), now)}`;
}
