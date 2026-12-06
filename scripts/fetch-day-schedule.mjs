#!/usr/bin/env node
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import * as cheerio from "cheerio";

const CALENDAR_URL = "https://osborn.ryeschools.org/calendar";
const outputPath = join("docs", "osborn-day-schedule.ics");

export function parseCycleDays(html) {
  const $ = cheerio.load(html);
  const events = [];

  $(".fsCalendarDaybox").each((_, daybox) => {
    const dateElement = $(daybox).find(".fsCalendarDate").first();
    const year = Number(dateElement.attr("data-year"));
    const month = Number(dateElement.attr("data-month"));
    const day = Number(dateElement.attr("data-day"));
    if (!year || !Number.isInteger(month) || !day) return;

    $(daybox).find(".fsCalendarEventTitle").each((__, event) => {
      const summary = $(event).attr("title")?.trim();
      if (!/^Day [1-6]$/.test(summary || "")) return;
      events.push({
        date: `${year}${String(month + 1).padStart(2, "0")}${String(day).padStart(2, "0")}`,
        summary,
      });
    });
  });

  return events;
}

export function buildCalendar(events) {
  const uniqueEvents = [...new Map(events.map((event) => [event.date, event])).values()]
    .sort((left, right) => left.date.localeCompare(right.date));
  if (!uniqueEvents.length) throw new Error("The Osborn calendar did not contain any cycle days");

  return [
    "BEGIN:VCALENDAR",
    "VERSION:2.0",
    "PRODID:-//Lunchfeed//Osborn Day Schedule//EN",
    "CALSCALE:GREGORIAN",
    "X-WR-CALNAME:Osborn Day Schedule",
    ...uniqueEvents.flatMap(({ date, summary }) => [
      "BEGIN:VEVENT",
      `DTSTART;VALUE=DATE:${date}`,
      `SUMMARY:${summary}`,
      "END:VEVENT",
    ]),
    "END:VCALENDAR",
    "",
  ].join("\r\n");
}

function schoolYearMonths(now) {
  const startYear = now.getUTCFullYear() - (now.getUTCMonth() < 7 ? 1 : 0);
  return Array.from({ length: 10 }, (_, offset) => {
    const month = 8 + offset;
    const year = startYear + Math.floor(month / 12);
    return `${year}-${String((month % 12) + 1).padStart(2, "0")}`;
  });
}

function validateCoverage(events, months) {
  const eventMonths = new Set();
  for (const { date } of events) {
    const isoDate = date.replace(/^(\d{4})(\d{2})(\d{2})$/, "$1-$2-$3");
    const parsed = new Date(`${isoDate}T00:00:00Z`);
    if (Number.isNaN(parsed.getTime()) || parsed.toISOString().slice(0, 10) !== isoDate) {
      throw new Error(`Invalid cycle date: ${date}`);
    }
    eventMonths.add(isoDate.slice(0, 7));
  }
  const missing = months.filter((month) => !eventMonths.has(month));
  if (missing.length) throw new Error(`Missing cycle days for ${missing.join(", ")}`);
}

function validateCachedCalendar(path, months) {
  const calendar = readFileSync(path, "utf8").replaceAll("\r\n", "\n");
  const events = Array.from(
    calendar.matchAll(/^BEGIN:VEVENT\nDTSTART;VALUE=DATE:(\d{8})\nSUMMARY:(Day [1-6])\nEND:VEVENT$/gm),
    ([, date, summary]) => ({ date, summary }),
  );
  // Compare against the generated format to catch truncated or malformed feeds.
  if (buildCalendar(events).replaceAll("\r\n", "\n").trimEnd() !== calendar.trimEnd()) {
    throw new Error("Invalid saved Osborn day schedule");
  }
  validateCoverage(events, months);
}

async function fetchSchoolYear(months, fetchImpl) {
  const events = [];
  for (const month of months) {
    const calendarUrl = new URL(CALENDAR_URL);
    calendarUrl.searchParams.set("cal_date", `${month}-01`);
    const response = await fetchImpl(calendarUrl, {
      headers: { "user-agent": "lunchfeed/1.0 (+school day-cycle calendar)" },
      signal: AbortSignal.timeout(30_000),
    });
    if (!response.ok) throw new Error(`GET ${calendarUrl} failed: ${response.status}`);
    events.push(...parseCycleDays(await response.text()));
  }
  return events;
}

export async function refreshDaySchedule({ path = outputPath, now = new Date(), fetchImpl = fetch } = {}) {
  const months = schoolYearMonths(now);
  let events;
  try {
    events = await fetchSchoolYear(months, fetchImpl);
    validateCoverage(events, months);
  } catch (refreshError) {
    try {
      validateCachedCalendar(path, months);
    } catch (cacheError) {
      throw new Error(`Osborn refresh failed (${refreshError.message}). No usable saved calendar (${cacheError.message}).`);
    }
    return { warning: `Osborn refresh failed (${refreshError.message}). Keeping ${path}.` };
  }

  const calendar = buildCalendar(events);
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, calendar, "utf8");
  return { count: new Set(events.map(({ date }) => date)).size };
}

if (process.argv[1] && fileURLToPath(import.meta.url) === resolve(process.argv[1])) {
  const { count, warning } = await refreshDaySchedule();
  if (warning) {
    console.warn(process.env.GITHUB_ACTIONS === "true" ? `::warning::${warning}` : warning);
  } else {
    console.log(`Wrote ${outputPath} (${count} cycle days)`);
  }
}
