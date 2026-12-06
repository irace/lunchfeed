import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { buildCalendar, parseCycleDays, refreshDaySchedule } from "../scripts/fetch-day-schedule.mjs";

test("parses cycle days from the public calendar page", () => {
  const html = `
    <div class="fsCalendarDaybox">
      <div class="fsCalendarDate" data-day="8" data-year="2026" data-month="8"></div>
      <a class="fsCalendarEventTitle" title="Day 1"></a>
      <a class="fsCalendarEventTitle" title="Back to School"></a>
    </div>`;

  assert.deepEqual(parseCycleDays(html), [{ date: "20260908", summary: "Day 1" }]);
});

test("builds a sorted calendar and removes adjacent-month duplicates", () => {
  const calendar = buildCalendar([
    { date: "20260909", summary: "Day 2" },
    { date: "20260908", summary: "Day 1" },
    { date: "20260909", summary: "Day 2" },
  ]);

  assert.match(calendar, /DTSTART;VALUE=DATE:20260908\r\nSUMMARY:Day 1/);
  assert.equal(calendar.match(/DTSTART;VALUE=DATE:20260909/g)?.length, 1);
  assert.ok(calendar.indexOf("20260908") < calendar.indexOf("20260909"));
});

const now = new Date("2026-12-05T12:00:00Z");
const savedCalendar = buildCalendar([
  "202609", "202610", "202611", "202612", "202701",
  "202702", "202703", "202704", "202705", "202706",
].map((month) => ({ date: `${month}10`, summary: "Day 2" })));

function temporaryCalendar(t) {
  const directory = mkdtempSync(join(tmpdir(), "lunchfeed-days-"));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  return join(directory, "osborn-day-schedule.ics");
}

function calendarPage(url) {
  const [year, month] = url.searchParams.get("cal_date").split("-");
  return new Response(`
    <div class="fsCalendarDaybox">
      <div class="fsCalendarDate" data-day="8" data-year="${year}" data-month="${Number(month) - 1}"></div>
      <a class="fsCalendarEventTitle" title="Day 1"></a>
    </div>`);
}

test("writes a fresh schedule when all school-year months have cycle days", async (t) => {
  const path = temporaryCalendar(t);
  const { count } = await refreshDaySchedule({ path, now, fetchImpl: calendarPage });

  assert.equal(count, 10);
  const calendar = readFileSync(path, "utf8");
  assert.match(calendar, /DTSTART;VALUE=DATE:20260908/);
  assert.match(calendar, /DTSTART;VALUE=DATE:20270608/);
});

test("preserves the saved schedule when a monthly request gets a 403", async (t) => {
  const path = temporaryCalendar(t);
  writeFileSync(path, savedCalendar);

  const { warning } = await refreshDaySchedule({
    path,
    now,
    fetchImpl: (url) => url.searchParams.get("cal_date") === "2026-10-01"
      ? new Response(null, { status: 403 })
      : calendarPage(url),
  });

  assert.match(warning, /2026-10-01 failed: 403.*Keeping/);
  assert.equal(readFileSync(path, "utf8"), savedCalendar);
});

test("preserves the saved schedule when the source returns partial coverage", async (t) => {
  const path = temporaryCalendar(t);
  writeFileSync(path, savedCalendar);

  const { warning } = await refreshDaySchedule({
    path,
    now,
    fetchImpl: (url) => url.searchParams.get("cal_date") === "2027-06-01"
      ? new Response("<html>Unexpected page</html>")
      : calendarPage(url),
  });

  assert.match(warning, /Missing cycle days for 2027-06.*Keeping/);
  assert.equal(readFileSync(path, "utf8"), savedCalendar);
});

test("fails a blocked refresh when the saved schedule is missing, invalid, or stale", async (t) => {
  const path = temporaryCalendar(t);
  const options = { path, now, fetchImpl: () => new Response(null, { status: 403 }) };

  await assert.rejects(refreshDaySchedule(options), /403.*No usable saved calendar.*ENOENT/);
  writeFileSync(path, savedCalendar.replace("END:VCALENDAR", ""));
  await assert.rejects(refreshDaySchedule(options), /403.*Invalid saved Osborn day schedule/);
  writeFileSync(path, savedCalendar);
  await assert.rejects(
    refreshDaySchedule({ ...options, now: new Date("2027-09-01T12:00:00Z") }),
    /403.*Missing cycle days for 2027-09/,
  );
});
