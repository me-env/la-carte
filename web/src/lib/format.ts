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

const numeric = new Intl.RelativeTimeFormat("en", { numeric: "always" });
/** iOS `.relative(presentation: .named)`: "yesterday", "last week", "now". */
const named = new Intl.RelativeTimeFormat("en", { numeric: "auto" });

/** "in 23 hours", "in 5 minutes", "2 minutes ago"; `presentation: "named"` says "yesterday" for "1 day ago". */
export function relative(date: Date, now: Date, presentation: "numeric" | "named" = "numeric"): string {
  const formatter = presentation === "named" ? named : numeric;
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

/** iOS `.dateTime.day().month().year()`: "12 Nov 2026". */
const day = new Intl.DateTimeFormat("en-GB", { day: "numeric", month: "short", year: "numeric" });

/** An access token's footnote (030d): "Created 12 Nov 2026 · Last used 2 hours ago · Expires 10 Feb 2027". */
export function tokenDetail(
  token: { created_at: string; last_used_at: string | null; expires_at: string | null },
  now: Date,
): string {
  return [
    `Created ${day.format(new Date(token.created_at))}`,
    token.last_used_at ? `Last used ${relative(new Date(token.last_used_at), now, "named")}` : "Never used",
    token.expires_at ? `Expires ${day.format(new Date(token.expires_at))}` : "Never expires",
  ].join(" · ");
}
