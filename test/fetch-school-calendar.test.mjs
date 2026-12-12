import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { refreshSchoolCalendar } from "../scripts/fetch-school-calendar.mjs";

const url = "https://example.com/subscription/test-token/cal/1";
const original = [
  "BEGIN:VCALENDAR",
  "VERSION:2.0",
  "PRODID:-//Lunchfeed//Test Calendar//EN",
  "UID:calendar-1@example.com",
  "BEGIN:VEVENT",
  "UID:early-dismissal@example.com",
  "DTSTAMP:20261212T172000Z",
  "DTSTART:20261223T170000Z",
  "SUMMARY:Early dismissal – grades K–5",
  "DESCRIPTION:Check with the school for",
  " pickup details.",
  "END:VEVENT",
  "END:VCALENDAR",
  "",
].join("\r\n");

function temporaryCalendar(t) {
  const directory = mkdtempSync(join(tmpdir(), "lunchfeed-school-"));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  return join(directory, "osborn-school-calendar.ics");
}

test("publishes the original ICS bytes and preserves event changes", async (t) => {
  const path = temporaryCalendar(t);
  const result = await refreshSchoolCalendar({
    path,
    url,
    fetchImpl: (requestedUrl) => {
      assert.equal(requestedUrl, url);
      return new Response(original);
    },
  });
  assert.equal(result.updated, true);
  assert.deepEqual(readFileSync(path), Buffer.from(original));

  const revised = original.replace("172000Z", "182000Z").replace("UID:early-dismissal", "UID:updated-dismissal");
  assert.equal((await refreshSchoolCalendar({ path, url, fetchImpl: () => new Response(revised) })).updated, true);
  assert.deepEqual(readFileSync(path), Buffer.from(revised));
});

test("reuses the cache when only the calendar UID and download timestamps change", async (t) => {
  const path = temporaryCalendar(t);
  writeFileSync(path, original);

  const result = await refreshSchoolCalendar({
    path,
    url,
    fetchImpl: () => new Response(original.replace("172000Z", "182000Z").replace("calendar-1", "calendar-2")),
  });
  assert.equal(result.updated, false);
  assert.deepEqual(readFileSync(path), Buffer.from(original));
});

test("keeps the cached feed after an HTTP error or invalid response", async (t) => {
  const path = temporaryCalendar(t);
  writeFileSync(path, original);

  for (const response of [
    new Response(null, { status: 403 }),
    new Response("<html>Login required</html>"),
    new Response(original.replace("END:VCALENDAR", "")),
  ]) {
    const result = await refreshSchoolCalendar({ path, url, fetchImpl: () => response });
    assert.match(result.warning, /Keeping/);
    assert.deepEqual(readFileSync(path), Buffer.from(original));
  }
});

test("reports a failed download without exposing the subscription URL", async (t) => {
  const path = temporaryCalendar(t);
  await assert.rejects(refreshSchoolCalendar({
    path,
    url,
    fetchImpl: () => { throw new Error(`Failed to fetch ${url}`); },
  }), { message: "Could not download the Osborn school calendar. No usable saved school calendar." });
});
