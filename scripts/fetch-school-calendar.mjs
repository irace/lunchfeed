import { randomUUID } from "node:crypto";
import { mkdir, readFile, rename, rm, writeFile } from "node:fs/promises";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const outputPath = join("docs", "osborn-school-calendar.ics");

function isCalendar(text) {
  const calendar = text?.trim();
  return calendar && /^BEGIN:VCALENDAR\r?\n/i.test(calendar)
    && /^VERSION:2\.0\r?$/im.test(calendar)
    && /^BEGIN:VEVENT\r?$/im.test(calendar)
    && /^END:VEVENT\r?$/im.test(calendar)
    && /\r?\nEND:VCALENDAR$/i.test(calendar);
}

function comparableCalendar(calendar) {
  const firstComponent = calendar.search(/^BEGIN:(?!VCALENDAR\r?$)/im);
  // The PTO regenerates the calendar UID and every event's DTSTAMP on download.
  const header = calendar.slice(0, firstComponent).replace(/^UID:[^\r\n]*\r?\n/im, "");
  const components = calendar.slice(firstComponent).replace(/^DTSTAMP:\d{8}T\d{6}Z\r?\n/gm, "");
  return header + components;
}

async function downloadCalendar(url, fetchImpl) {
  if (!url) throw new Error("OSBORN_SCHOOL_CALENDAR_URL is missing");

  let response;
  let calendar;
  try {
    response = await fetchImpl(url, { signal: AbortSignal.timeout(30_000) });
    if (response.ok) calendar = Buffer.from(await response.arrayBuffer());
  } catch {
    // Fetch errors can include the tokenized URL in their cause.
    throw new Error("Could not download the Osborn school calendar");
  }

  if (!response.ok) throw new Error(`Osborn school calendar returned HTTP ${response.status}`);
  if (!isCalendar(calendar.toString("utf8"))) {
    throw new Error("The Osborn school calendar response is not a complete iCalendar feed");
  }
  return calendar;
}

export async function refreshSchoolCalendar({
  path = outputPath,
  url = process.env.OSBORN_SCHOOL_CALENDAR_URL,
  fetchImpl = fetch,
} = {}) {
  const saved = await readFile(path, "utf8").catch((error) => {
    if (error.code !== "ENOENT") throw error;
  });
  let calendar;
  try {
    calendar = await downloadCalendar(url, fetchImpl);
  } catch (error) {
    if (!isCalendar(saved)) throw new Error(`${error.message}. No usable saved school calendar.`);
    return { warning: `${error.message}. Keeping ${path}.` };
  }

  if (isCalendar(saved) && comparableCalendar(saved) === comparableCalendar(calendar.toString("utf8"))) {
    return { updated: false };
  }

  await mkdir(dirname(path), { recursive: true });
  const temporaryPath = `${path}.${randomUUID()}.tmp`;
  try {
    await writeFile(temporaryPath, calendar);
    await rename(temporaryPath, path);
  } finally {
    await rm(temporaryPath, { force: true });
  }
  return { updated: true };
}

if (process.argv[1] && fileURLToPath(import.meta.url) === resolve(process.argv[1])) {
  const { updated, warning } = await refreshSchoolCalendar();
  if (warning) {
    console.warn(process.env.GITHUB_ACTIONS === "true" ? `::warning::${warning}` : warning);
  } else {
    console.log(updated ? `Wrote ${outputPath}` : `No event changes in ${outputPath}`);
  }
}
