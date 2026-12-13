import assert from "node:assert/strict";
import test from "node:test";
import { buildSchoolCalendar } from "../scripts/build-school-calendar.mjs";
import { categorizeSchoolEvent } from "../src/school-calendar-categories.mjs";

const now = new Date("2026-12-18T12:00:00Z");

test("assigns the reviewed rules and keeps ambiguous titles under Other", () => {
  assert.deepEqual(categorizeSchoolEvent(" Early-Dismissal – PT Conference "), {
    title: " Early-Dismissal – PT Conference ", categoryId: "schedule-changes", grades: [], notice: "early-dismissal",
  });
  assert.equal(categorizeSchoolEvent("Labor Day").notice, "closure");
  assert.equal(categorizeSchoolEvent("1 Hour Delay").notice, "delay");
  assert.equal(categorizeSchoolEvent("Winter Concert Gr 4 & 5").categoryId, "school-events");
  assert.equal(categorizeSchoolEvent("BINGO: Grades K-2").categoryId, "pto-family-events");
  assert.equal(categorizeSchoolEvent("Snow/Emergency Make-up Day").categoryId, "other");
});

test("extracts explicit grade audiences without treating other numbers as grades", () => {
  const examples = [
    ["Japanese Culture Day – 3rd Grade", ["3"]],
    ["5th Gr Play Dress Rehearsal – Cast 2", ["5"]],
    ["BINGO: Grades K-2", ["K", "1", "2"]],
    ["Visiting Author Stuart Gibbs (Gr 3-5)", ["3", "4", "5"]],
    ["VIP Dance: Grades 3–5", ["3", "4", "5"]],
    ["Winter Concert Gr 4 & 5: B, O, C", ["4", "5"]],
    ["Assembly (Gr. 3, 1, and 3)", ["1", "3"]],
    ["4th and 5th Grade Concert", ["4", "5"]],
    ["RMS Tour for Incoming 6th Grade", ["5"]],
    ["Incoming 6th Grade Parent Orientation", ["5"]],
    ["No School – Grade 5 Staff Conference", []],
    ["Cast 2: 100th Day of School", []],
    ["6th Grade Dance", []],
    ["Concert for Grades 3-12", []],
    ["Concert for Grades 5-3", []],
  ];
  for (const [title, grades] of examples) {
    assert.deepEqual(categorizeSchoolEvent(title).grades, grades, title);
  }
});

test("publishes multi-day and weekend events even without a lunch menu", () => {
  const source = [
    "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Lunchfeed Test//EN",
    "BEGIN:VEVENT", "UID:book-fair", "SUMMARY:Book Fair", "DTSTART;VALUE=DATE:20261207",
    "DTEND;VALUE=DATE:20261212", "END:VEVENT",
    "BEGIN:VEVENT", "UID:weekend", "SUMMARY:Community Social (Grades 1–3)",
    "DTSTART;VALUE=DATE:20261212", "END:VEVENT",
    "END:VCALENDAR", "",
  ].join("\r\n");
  const calendar = buildSchoolCalendar(source, now);
  const [bookFair, weekend] = calendar.events;
  assert.equal(calendar.version, 2);
  assert.equal(calendar.events.length, 2);
  assert.equal(bookFair.startDate, "2026-12-07");
  assert.equal(bookFair.endDateExclusive, "2026-12-12");
  assert.deepEqual(bookFair.grades, []);
  assert.equal(weekend.startDate, "2026-12-12");
  assert.equal(weekend.categoryId, "other");
  assert.deepEqual(weekend.grades, ["1", "2", "3"]);
});

test("preserves timed instants and expands recurring events with stable IDs", () => {
  const source = [
    "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Lunchfeed Test//EN",
    "BEGIN:VEVENT", "UID:evening", "SUMMARY:Concert", "DTSTART:20261218T000000Z", "DTEND:20261218T050000Z", "END:VEVENT",
    "BEGIN:VEVENT", "UID:series", "SUMMARY:School Assembly", "DTSTART;VALUE=DATE:20261209",
    "RRULE:FREQ=WEEKLY;COUNT=3", "EXDATE;VALUE=DATE:20261216", "END:VEVENT",
    "BEGIN:VEVENT", "UID:cancelled", "SUMMARY:No School", "DTSTART;VALUE=DATE:20261218", "STATUS:CANCELLED", "END:VEVENT",
    "END:VCALENDAR", "",
  ].join("\r\n");

  const { events } = buildSchoolCalendar(source, now);
  assert.deepEqual(events.map(({ id }) => id), ["series/2026-12-09", "evening", "series/2026-12-23"]);
  const evening = events.find(({ id }) => id === "evening");
  assert.equal(evening.startsAt, "2026-12-18T00:00:00.000Z");
  assert.equal(evening.startDate, "2026-12-17");
  assert.equal(evening.endDateExclusive, "2026-12-18");
});
