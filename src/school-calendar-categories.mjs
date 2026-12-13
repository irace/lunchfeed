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

export function categorizeSchoolEvent(title) {
  const normalized = title.normalize("NFKC").toLowerCase().replaceAll(/[^\p{L}\p{N}]+/gu, " ").trim();
  const rule = rules.find(({ pattern }) => pattern.test(normalized));
  return {
    title: rule?.displayTitle ?? title,
    categoryId: rule?.categoryId ?? "other",
    ...(rule?.notice && { notice: rule.notice }),
  };
}
