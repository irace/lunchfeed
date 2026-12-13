import { randomUUID } from "node:crypto";
import { readFile, rename, rm, writeFile } from "node:fs/promises";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import ical from "node-ical";
import { categories, categorizeSchoolEvent } from "../src/school-calendar-categories.mjs";

const input = "docs/osborn-school-calendar.ics";
const output = "docs/osborn-school-calendar.json";
const schoolTimeZone = "America/New_York";
const dayFormat = new Intl.DateTimeFormat("sv-SE", { timeZone: schoolTimeZone, dateStyle: "short" });

function dayString(date, allDay) {
  // DATE values are floating civil dates. node-ical returns unqualified DATEs at local midnight.
  if (!allDay) return dayFormat.format(date);
  return new Intl.DateTimeFormat("sv-SE", { timeZone: date.tz, dateStyle: "short" }).format(date);
}

function nextDay(day) {
  const date = new Date(`${day}T00:00:00Z`);
  date.setUTCDate(date.getUTCDate() + 1);
  return date.toISOString().slice(0, 10);
}

function text(value) {
  return (typeof value === "string" ? value : value?.val)?.trim() || undefined;
}

function serializeEvent(event, start, end, allDay, id) {
  if (!id || !Number.isFinite(start?.getTime()) || !Number.isFinite(end?.getTime()) || end < start) {
    throw new Error(`Invalid dates or UID for school calendar event ${text(event.summary) ?? "(untitled)"}`);
  }
  const startDate = dayString(start, allDay);
  let endDateExclusive = nextDay(startDate);
  if (end > start) {
    endDateExclusive = allDay ? dayString(end, true) : nextDay(dayString(new Date(end.getTime() - 1), false));
  }

  return {
    id,
    ...categorizeSchoolEvent(text(event.summary) ?? "Untitled event"),
    startDate,
    endDateExclusive,
    startsAt: allDay ? undefined : start.toISOString(),
    endsAt: allDay || end.getTime() === start.getTime() ? undefined : end.toISOString(),
    location: text(event.location),
    description: text(event.description),
    url: text(event.url),
  };
}

export function buildSchoolCalendar(source, now = new Date()) {
  const components = Object.values(ical.sync.parseICS(source)).filter((component) => component.type === "VEVENT");
  if (!components.length) throw new Error("The Osborn calendar has no events");

  // Limit open-ended series to the previous, current, and following school years.
  const [year, month] = dayFormat.format(now).split("-").map(Number);
  const schoolYear = month < 7 ? year - 1 : year;
  const from = new Date(`${schoolYear - 1}-07-01T00:00:00-04:00`);
  const to = new Date(`${schoolYear + 2}-06-30T23:59:59-04:00`);
  const events = [];
  for (const event of components) {
    if (event.status?.toUpperCase() === "CANCELLED") continue;
    if (!event.rrule) {
      events.push(serializeEvent(event, event.start, event.end, event.datetype === "date", event.uid));
      continue;
    }

    for (const occurrence of ical.expandRecurringEvent(event, { from, to, expandOngoing: true })) {
      if (occurrence.event.status?.toUpperCase() === "CANCELLED") continue;
      const originalStart = occurrence.event.recurrenceid ?? occurrence.start;
      const key = occurrence.isFullDay ? dayString(originalStart, true) : originalStart.toISOString();
      events.push(serializeEvent(occurrence.event, occurrence.start, occurrence.end, occurrence.isFullDay,
        `${event.uid}/${key}`));
    }
  }

  events.sort((a, b) => a.startDate.localeCompare(b.startDate)
    || (a.startsAt ?? "").localeCompare(b.startsAt ?? "") || a.id.localeCompare(b.id));
  if (new Set(events.map(({ id }) => id)).size !== events.length) throw new Error("Duplicate Osborn event IDs");
  return { version: 1, categories, events };
}

if (process.argv[1] && fileURLToPath(import.meta.url) === resolve(process.argv[1])) {
  const calendar = buildSchoolCalendar(await readFile(input, "utf8"));
  const temporaryPath = `${output}.${randomUUID()}.tmp`;
  try {
    await writeFile(temporaryPath, `${JSON.stringify(calendar, null, 2)}\n`);
    await rename(temporaryPath, output);
  } finally {
    await rm(temporaryPath, { force: true });
  }
  console.log(`Wrote ${output} (${calendar.events.length} events)`);
}
