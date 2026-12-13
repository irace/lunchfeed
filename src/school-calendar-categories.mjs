export const categories = [
  { id: "schedule-changes", name: "Schedule Changes", defaultVisible: true },
  { id: "school-events", name: "School Events", defaultVisible: false },
  { id: "pto-family-events", name: "PTO & Family Events", defaultVisible: false },
  { id: "other", name: "Other", defaultVisible: false },
];

// The first matching rule wins. Match phrases or known exceptions, and leave ambiguous titles in Other.
const rules = [
  { pattern: /^labor day$/, categoryId: "schedule-changes", notice: "closure", displayTitle: "No School – Labor Day" },
  { pattern: /^(?:no school|school closed)\b/, categoryId: "schedule-changes", notice: "closure" },
  { pattern: /^early dismissal\b/, categoryId: "schedule-changes", notice: "early-dismissal" },
  { pattern: /^(?:delayed opening|\d+ hours? delay|\d+ minutes? delay)\b/, categoryId: "schedule-changes", notice: "delay" },
  {
    pattern: /\b(?:pto|book fair|bingo|scare fair|movie night|osborn eats|vip dance)\b/,
    categoryId: "pto-family-events",
  },
  {
    pattern: /\b(?:osborn social|parents? social|speaker event|fundraiser|new famil(?:y|ies))\b/,
    categoryId: "pto-family-events",
  },
  {
    pattern: /\b(?:concert|assembly|field day|picture (?:retake )?day|stem night|steam night|orientation)\b/,
    categoryId: "school-events",
  },
  {
    pattern: /\b(?:play|audition|rehearsal|parade|graduation|ceremony|school night|visiting author|class tour|culture day)\b/,
    categoryId: "school-events",
  },
  {
    pattern: /\b(?:school day|day of school|art show|color wars|school trip|broadway trip|osborn mile|circus arts|read aloud day)\b/,
    categoryId: "school-events",
  },
];

const gradeCodes = ["K", "1", "2", "3", "4", "5"];
const gradeMarker = String.raw`\b(?:grades?|gr|g-r)\b\.?`;
const ordinal = String.raw`\d+(?:st|nd|rd|th)\b`;
const grade = String.raw`(?:k|\d+(?:st|nd|rd|th)?)\b`;
const rangeSeparator = /\s*(?:[-–—]|\bto\b)\s*/;
const listSeparator = /\s*(?:,\s*(?:and\b)?|[&+/]|\band\b)\s*/;

function gradeList(token) {
  const range = `${token}(?:${rangeSeparator.source}${token})?`;
  return `${range}(?:${listSeparator.source}${range})*`;
}

const gradeReferences = new RegExp(
  String.raw`${gradeMarker}\s*:?\s*(${gradeList(grade)})|\b(${gradeList(ordinal)})\s+${gradeMarker}`,
  "g",
);

function gradesForTitle(title) {
  // Osborn's incoming sixth-grade orientation and tour are for its current fifth graders.
  if (/\bincoming 6th grade\b/.test(title)) return ["5"];

  const grades = new Set();
  for (const [, afterMarker, beforeMarker] of title.matchAll(gradeReferences)) {
    for (const entry of (afterMarker ?? beforeMarker).split(listSeparator)) {
      const [first, last = first] = entry.split(rangeSeparator).map((token) =>
        gradeCodes.indexOf(token.replace(/(?:st|nd|rd|th)$/, "").toUpperCase()));
      if (first < 0 || last < first) return [];
      for (const code of gradeCodes.slice(first, last + 1)) grades.add(code);
    }
  }
  return gradeCodes.filter((code) => grades.has(code));
}

export function categorizeSchoolEvent(title) {
  const original = title.normalize("NFKC").toLowerCase();
  const normalized = original.replaceAll(/[^\p{L}\p{N}]+/gu, " ").trim();
  const rule = rules.find(({ pattern }) => pattern.test(normalized));
  return {
    title: rule?.displayTitle ?? title,
    categoryId: rule?.categoryId ?? "other",
    grades: rule?.notice ? [] : gradesForTitle(original),
    ...(rule?.notice && { notice: rule.notice }),
  };
}
