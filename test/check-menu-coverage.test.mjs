import assert from "node:assert/strict";
import test from "node:test";
import { checkMenuCoverage } from "../scripts/check-menu-coverage.mjs";
import { buildCalendar } from "../scripts/fetch-day-schedule.mjs";

const days = buildCalendar([
  { date: "20261223", summary: "Day 1" },
  { date: "20270104", summary: "Day 2" },
  { date: "20270105", summary: "Day 3" },
]);
const input = {
  daySchedule: days,
  schoolEvents: [{ notice: "early-dismissal", startDate: "2026-12-23", endDateExclusive: "2026-12-24" }],
  menus: [{ days: { "2026-12-22": { title: "Pasta" } } }],
};

test("reports a missing January menu during the preceding school break", () => {
  assert.deepEqual(checkMenuCoverage({ ...input, now: new Date("2027-01-01T16:37:00Z") }), {
    week: "2027-01-04",
    schoolDays: ["2027-01-04", "2027-01-05"],
    missing: true,
  });
});

test("skips a full break and a week of only early dismissal", () => {
  for (const now of ["2026-12-18T16:37:00Z", "2026-12-25T16:37:00Z"]) {
    assert.equal(checkMenuCoverage({ ...input, now: new Date(now) }).missing, false);
  }
});

test("finds imported meals in the next month's rolling feed", () => {
  const menus = [...input.menus, { days: { "2027-01-05": { title: "Tacos" } } }];
  const result = checkMenuCoverage({ ...input, menus, now: new Date("2027-01-04T02:00:00Z") });
  assert.equal(result.week, "2027-01-04");
  assert.equal(result.missing, false);
});
