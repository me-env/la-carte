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

/** iOS `.dateTime.day().month()`, plus `.year()` outside the current year: "12 Nov", "10 Feb 2027". */
const dayMonth = new Intl.DateTimeFormat("en-GB", { day: "numeric", month: "short" });
const dayMonthYear = new Intl.DateTimeFormat("en-GB", { day: "numeric", month: "short", year: "numeric" });

function day(date: Date, now: Date): string {
  return (date.getFullYear() === now.getFullYear() ? dayMonth : dayMonthYear).format(date);
}

/** The editor pane's footnote from 1024 px (web-app.md §14.8): "Added 12 Nov". */
export function addedText(createdAt: string, now: Date): string {
  return `Added ${day(new Date(createdAt), now)}`;
}

/** An access token's footnote parts (030d, web-app.md §5): "Created 12 Nov", "Last used 2 hours ago" or "Never used",
 *  and "Expires 10 Feb 2027" when it expires. The view keeps each part on one line. */
export function tokenDetail(
  token: { created_at: string; last_used_at: string | null; expires_at: string | null },
  now: Date,
): string[] {
  const parts = [
    `Created ${day(new Date(token.created_at), now)}`,
    token.last_used_at ? `Last used ${relative(new Date(token.last_used_at), now, "named")}` : "Never used",
  ];
  if (token.expires_at) parts.push(`Expires ${day(new Date(token.expires_at), now)}`);
  return parts;
}
