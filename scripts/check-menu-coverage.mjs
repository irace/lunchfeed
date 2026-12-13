#!/usr/bin/env node
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";

const easternDate = new Intl.DateTimeFormat("sv-SE", {
  timeZone: "America/New_York",
  dateStyle: "short",
});

export function checkMenuCoverage({ daySchedule, schoolEvents, menus, now = new Date() }) {
  const monday = new Date(`${easternDate.format(now)}T00:00:00Z`);
  const daysUntilNextMonday = (8 - monday.getUTCDay()) % 7 || 7;
  monday.setUTCDate(monday.getUTCDate() + daysUntilNextMonday);
  const friday = new Date(monday);
  friday.setUTCDate(friday.getUTCDate() + 4);
  const from = monday.toISOString().slice(0, 10);
  const to = friday.toISOString().slice(0, 10);

  const schoolDays = [...daySchedule.matchAll(/^DTSTART;VALUE=DATE:(\d{4})(\d{2})(\d{2})\r?$/gm)]
    .map(([, year, month, day]) => `${year}-${month}-${day}`)
    .filter((date) => date >= from && date <= to)
    .filter((date) => !schoolEvents.some(({ notice, startDate, endDateExclusive }) =>
      (notice === "closure" || notice === "early-dismissal")
        && startDate <= date && date < endDateExclusive,
    ));
  const hasLunch = schoolDays.some((date) => menus.some(({ days }) => days[date]?.title));
  return { week: from, schoolDays, missing: schoolDays.length > 0 && !hasLunch };
}

if (process.argv[1] && fileURLToPath(import.meta.url) === resolve(process.argv[1])) {
  const read = (name) => readFileSync(new URL(`../docs/${name}`, import.meta.url), "utf8");
  const result = checkMenuCoverage({
    daySchedule: read("osborn-day-schedule.ics"),
    schoolEvents: JSON.parse(read("osborn-school-calendar.json")).events,
    menus: JSON.parse(read("rye-lunch-latest.json")).months,
  });
  if (result.missing) {
    const message = `No Osborn lunches for the week of ${result.week}. Run Import lunch menu once the district posts the PDF.`;
    console.error(process.env.GITHUB_ACTIONS === "true" ? `::error::${message}` : message);
    process.exitCode = 1;
  } else {
    console.log(result.schoolDays.length
      ? `Lunch data is published for the week of ${result.week}.`
      : `No regular Osborn school days during the week of ${result.week}.`);
  }
}
