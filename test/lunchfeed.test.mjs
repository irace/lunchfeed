import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";
import {
  MenuNotPublishedError,
  findElementaryMenuAsset,
  findPtoMenuAsset,
  isFreeOpenRouterModel,
  mergeMenus,
  menuToIcs,
  ocrMenuImages,
  requireImageMimeType,
  resolveMonth,
  structureMenu,
  structureMenuWithFallback,
  validateMenu,
  weekdayDateGuide,
} from "../src/lunchfeed.mjs";

const page = `
<section class="fsElement fsPanel">
  <header><h2>Elementary School Lunch Menu</h2></header>
  <img data-resource-title="ElementarySeptemberMenu2026.jpg"
       data-image-sizes='[{%22url%22:%22https://cdn.example/small.jpg%22,%22width%22:256},{%22url%22:%22https://cdn.example/ElementarySeptemberMenu2026.jpg%22,%22width%22:1056}]'>
</section>
<section class="fsElement fsPanel">
  <header><h2>High School Lunch Menu</h2></header>
  <img src="https://cdn.example/SeptemberHighSchool2026.jpg" alt="High school menu">
</section>`;

const finalsiteDocumentPreview = `
<section class="fsElement fsPanel">
  <header><h2>Elementary School Lunch Menu</h2></header>
  <article class="fsResourceTypePdf">
    <a data-resource-title="UpdatedSeptemberElementaryMenu26pptx.pdf"
       href="https://cdn.example/raw/UpdatedSeptemberElementaryMenu26pptx.pdf">
      <img alt="UpdatedSeptemberElementaryMenu26pptx (PDF)"
           data-image-sizes='[{%22url%22:%22https://cdn.example/images/f_auto,q_auto,t_small/UpdatedSeptemberElementaryMenu26pptx.pdf%22,%22width%22:256},{%22url%22:%22https://cdn.example/images/f_auto,q_auto/UpdatedSeptemberElementaryMenu26pptx.pdf%22,%22width%22:792}]'>
    </a>
  </article>
</section>`;

test("resolves named months in UTC", () => {
  const now = new Date("2026-12-20T23:00:00Z");
  assert.equal(resolveMonth("current", now), "2026-12");
  assert.equal(resolveMonth("next", now), "2027-01");
  assert.equal(resolveMonth("2026-09", now), "2026-09");
});

test("discovers the target elementary image and ignores other panels", () => {
  assert.deepEqual(
    findElementaryMenuAsset(page, "https://school.example/food", "2026-09"),
    {
      url: "https://cdn.example/ElementarySeptemberMenu2026.jpg",
      kind: "image",
      label: "ElementarySeptemberMenu2026.jpg",
    },
  );
});

test("discovers Finalsite's rendered image preview for a document resource", () => {
  assert.deepEqual(
    findElementaryMenuAsset(finalsiteDocumentPreview, "https://school.example/food", "2026-09"),
    {
      url: "https://cdn.example/images/f_auto,q_auto/UpdatedSeptemberElementaryMenu26pptx.pdf",
      kind: "image",
      label: "UpdatedSeptemberElementaryMenu26pptx (PDF)",
    },
  );
});

test("discovers a yearless menu asset", () => {
  const yearlessMenu = finalsiteDocumentPreview.replaceAll(
    "UpdatedSeptemberElementaryMenu26pptx.pdf",
    "OctoberElementaryMenuUpdated9-28.pdf",
  ).replaceAll("UpdatedSeptemberElementaryMenu26pptx (PDF)", "OctoberElementaryMenuUpdated9-28 (PDF)");

  assert.deepEqual(
    findElementaryMenuAsset(yearlessMenu, "https://school.example/food", "2026-10"),
    {
      url: "https://cdn.example/images/f_auto,q_auto/OctoberElementaryMenuUpdated9-28.pdf",
      kind: "image",
      label: "OctoberElementaryMenuUpdated9-28 (PDF)",
    },
  );
});

test("accepts rendered image responses and rejects raw documents", () => {
  assert.equal(
    requireImageMimeType(new Response("image", { headers: { "content-type": "image/webp" } })),
    "image/webp",
  );
  assert.throws(
    () => requireImageMimeType(new Response("document", { headers: { "content-type": "application/pdf" } })),
    /unsupported content type: application\/pdf/,
  );
});

test("does not substitute the currently published month", () => {
  assert.throws(
    () => findElementaryMenuAsset(page, "https://school.example/food", "2026-10"),
    MenuNotPublishedError,
  );
});

test("does not substitute a menu explicitly labeled with another year", () => {
  const staleMenu = page.replaceAll("2026", "2025");
  assert.throws(
    () => findElementaryMenuAsset(staleMenu, "https://school.example/food", "2026-09"),
    MenuNotPublishedError,
  );
});

const districtFiles = "https://resources.finalsite.net/images/v1795539613/ryeschoolsorg/example";
const ptoPage = `
  <a href="${districtFiles}/DecElemenaryMenuupdated11-24.pdf"><img alt="LunchMenuDec2026"></a>
  <a href="${districtFiles}/ElementaryNovemberMenufinal10-30.pdf">Lunch Menu</a>
  <a href="${districtFiles}/RyeCSDElementaryLunchJanuary2026.pdf">Lunch Menu</a>
  <a href="${districtFiles}/RyeCSDElementaryLunchJanuary2027.pdf">Student Lunch Account</a>
  <a href="https://other.example/ryeschoolsorg/January2027.pdf">Lunch Menu</a>
  <a href="https://resources.finalsite.net/images/v1795539613/otherdistrict/January2027.pdf">Lunch Menu</a>
`;

test("finds the district menu in the PTO page's image and text links", () => {
  assert.deepEqual(findPtoMenuAsset(ptoPage, "2026-12"), {
    url: `${districtFiles}/DecElemenaryMenuupdated11-24.pdf`,
    kind: "pdf",
    label: "LunchMenuDec2026",
  });
  assert.equal(findPtoMenuAsset(ptoPage, "2026-11").url,
    `${districtFiles}/ElementaryNovemberMenufinal10-30.pdf`);
});

test("rejects stale, unrelated, and non-district links on the PTO page", () => {
  assert.throws(() => findPtoMenuAsset(ptoPage, "2027-01"), MenuNotPublishedError);
  const nextMenu = `<a href="${districtFiles}/ElementaryJanuary2027.pdf"><img alt="Lunch Menu January 2027"></a>`;
  assert.equal(findPtoMenuAsset(ptoPage + nextMenu, "2027-01").url,
    `${districtFiles}/ElementaryJanuary2027.pdf`);
});

test("provides authoritative weekday dates for fuzzy OCR", () => {
  assert.equal(
    weekdayDateGuide("2026-09"),
    "Monday dates: 7, 14, 21, 28\nTuesday dates: 1, 8, 15, 22, 29\nWednesday dates: 2, 9, 16, 23, 30\nThursday dates: 3, 10, 17, 24\nFriday dates: 4, 11, 18, 25",
  );
});

test("recognizes only OpenRouter's free model routes", () => {
  assert.equal(isFreeOpenRouterModel("openrouter/free"), true);
  assert.equal(isFreeOpenRouterModel("qwen/example:free"), true);
  assert.equal(isFreeOpenRouterModel("openai/gpt-5-mini"), false);
});

for (const { month, anchors, firstDate, lastDate, cellCount, bottom } of [
  {
    month: "2026-12",
    anchors: [[4, 1615, 300], [18, 1615, 680], [21, 515, 870]],
    firstDate: "2026-12-01", lastDate: "2026-12-25", cellCount: 19, bottom: 1050,
  },
  {
    month: "2026-11",
    anchors: [[6, 1615, 245], [20, 1615, 585], [30, 515, 925]],
    firstDate: "2026-11-02", lastDate: "2026-11-30", cellCount: 21, bottom: 1095,
  },
]) {
  test(`OCR preserves printed weeks without inventing footer dates for ${month}`, async () => {
    // December's printed grid ends on the 25th. Its bottom-of-page food
    // boilerplate must never be labeled as lunches for December 28–31.
    // Leave the second week's anchors unreadable to check interpolation too.
    const tsv = [
      "level\tpage_num\tblock_num\tpar_num\tline_num\tword_num\tleft\ttop\twidth\theight\tconf\ttext",
      ...anchors.map(
        ([day, left, top]) => `5\t1\t1\t1\t1\t1\t${left}\t${top}\t12\t15\t95\t${day}`,
      ),
    ].join("\n");
    let calls = 0;
    let terminated = false;
    const rectangles = [];
    const text = await ocrMenuImages([{ buffer: Buffer.from("image") }], {
      month,
      verifyMonth: month === "2026-12",
      createWorkerImpl: async () => ({
        setParameters: async () => {},
        terminate: async () => { terminated = true; },
        recognize: async (_image, options) => {
          if (calls++ === 0) {
            return { data: { blocks: [{ bbox: { x1: 1650, y1: 1275 } }], tsv, text: "" } };
          }
          if (month === "2026-12" && calls === 2) {
            return { data: { text: "December\n~ 2026" } };
          }
          rectangles.push(options.rectangle);
          return { data: { text: "Lunch" } };
        },
      }),
    });
    assert.ok(text.includes(`CELL ${firstDate}`));
    assert.ok(text.includes(`CELL ${lastDate}`));
    assert.ok(text.includes(`CELL ${month}-09`));
    assert.doesNotMatch(text, /CELL 2026-12-(?:28|29|30|31)/);
    assert.equal((text.match(/^CELL /gm) ?? []).length, cellCount);
    assert.ok(rectangles.every(({ top }) => top < bottom));
    assert.equal(terminated, true);
  });
}

test("manual OCR rejects an image labeled for a different month", async () => {
  await assert.rejects(
    ocrMenuImages([{ buffer: Buffer.from("image") }], {
      month: "2027-01",
      verifyMonth: true,
      createWorkerImpl: async () => ({
        recognize: async () => ({ data: { text: "December 2026" } }),
        terminate: async () => {},
      }),
    }),
    /Could not verify 2027-01/,
  );
});

test("uses a free OpenRouter model with JSON output and OCR text", async () => {
  let url;
  let request;
  const fetchImpl = async (value, options) => {
    url = value;
    request = options;
    return new Response(
      JSON.stringify({
        model: "qwen/example:free",
        choices: [{
          message: {
            content: '{"month":"2026-09","days":[{"date":"2026-09-01","title":"Tacos","sides":[],"alt":"","notes":[]}]}',
          },
        }],
      }),
      { status: 200, headers: { "content-type": "application/json" } },
    );
  };
  const result = await structureMenu({
    apiKey: "test-key",
    model: "openrouter/free",
    month: "2026-09",
    text: "CELL 2026-09-01 (Tuesday)\nTacos",
    fetchImpl,
  });
  const body = JSON.parse(request.body);
  assert.equal(result.data.month, "2026-09");
  assert.equal(result.model, "qwen/example:free");
  assert.equal(url, "https://openrouter.ai/api/v1/chat/completions");
  assert.equal(request.headers.authorization, "Bearer test-key");
  assert.equal(body.model, "openrouter/free");
  assert.equal(body.provider, undefined);
  assert.equal(body.response_format.type, "json_object");
  assert.equal(body.messages[1].content.at(-1).type, "text");
  assert.match(body.messages[1].content.at(-1).text, /Extracted menu OCR text/);
});

test("retries a transient OpenRouter failure", async () => {
  let attempts = 0;
  const fetchImpl = async () => {
    attempts += 1;
    if (attempts === 1) return new Response("busy", { status: 503 });
    return new Response(
      JSON.stringify({
        model: "qwen/example:free",
        choices: [{
          message: {
            content: '{"month":"2026-09","days":[{"date":"2026-09-01","title":"Tacos","sides":[],"alt":"","notes":[]}]}',
          },
        }],
      }),
      { status: 200 },
    );
  };
  await structureMenu({
    apiKey: "test-key",
    model: "openrouter/free",
    month: "2026-09",
    fetchImpl,
    maxAttempts: 2,
  });
  assert.equal(attempts, 2);
});

test("falls back to another free model when a provider fails", async () => {
  const requestedModels = [];
  const fetchImpl = async (_url, options) => {
    const model = JSON.parse(options.body).model;
    requestedModels.push(model);
    if (model === "first/example:free") return new Response("busy", { status: 503 });
    return new Response(
      JSON.stringify({
        model,
        choices: [{
          message: {
            content: '{"month":"2026-09","days":[{"date":"2026-09-01","title":"Tacos","sides":[],"alt":"","notes":[]}]}',
          },
        }],
      }),
      { status: 200 },
    );
  };

  const result = await structureMenuWithFallback({
    apiKey: "test-key",
    models: ["first/example:free", "second/example:free"],
    month: "2026-09",
    text: "CELL 2026-09-01 (Tuesday)\nTacos",
    fetchImpl,
  });

  assert.deepEqual(requestedModels, ["first/example:free", "second/example:free"]);
  assert.equal(result.requestedModel, "second/example:free");
});

test("validates, trims, and sorts model output", () => {
  const result = validateMenu(
    {
      month: "2026-09",
      days: [
        { date: "2026-09-02", title: " Pizza ", sides: [" Salad "], alt: "", notes: [] },
        { date: "2026-09-01", title: " Tacos ", sides: [], alt: " PBJ ", notes: [] },
      ],
    },
    "2026-09",
  );
  assert.deepEqual(Object.keys(result.days), ["2026-09-01", "2026-09-02"]);
  assert.equal(result.days["2026-09-01"].title, "Tacos");
});

test("omits completely empty closure days", () => {
  const result = validateMenu(
    {
      month: "2026-09",
      days: [
        { date: "2026-09-07", title: "", sides: [], alt: "", notes: [] },
        { date: "2026-09-08", title: "Chicken Tenders", sides: [], alt: "", notes: [] },
      ],
    },
    "2026-09",
  );
  assert.deepEqual(Object.keys(result.days), ["2026-09-08"]);
});

test("rejects model output that omits a populated OCR cell", () => {
  assert.throws(
    () => validateMenu(
      {
        month: "2026-09",
        days: [
          { date: "2026-09-15", title: "Pasta", sides: [], alt: "", notes: [] },
        ],
      },
      "2026-09",
      "Osborn",
      `CELL 2026-09-14 (Monday)
Grilled Chicken
Quinoa Salad
Roasted Zucchini
Honeydew
CELL 2026-09-15 (Tuesday)
Pasta`,
    ),
    /omitted populated lunch dates: 2026-09-14/,
  );
});

// Actual OCR from November 2026: the Veterans Day graphic and the four-line
// no-lunch notice previously triggered false missing-meal errors.
const novemberClosureOcr = `CELL 2026-11-11 (Wednesday)
11
=
FREAD
-.. 3 a

CELL 2026-11-18 (Wednesday)
Brunch for Lunch 1g
Pancake/Waffle
Hard Boiled Egg
Baked Tater Tots
Fresh Banana
100% Fruit Juice
Hormone Free Milk
Sushi Day at Osborn

CELL 2026-11-19 (Thursday)
Early 19
Dismissal
No Lunch
Served!`;

test("accepts omitted closure graphics and multiline no-lunch notices", () => {
  const result = validateMenu({
    month: "2026-11",
    days: [{ date: "2026-11-18", title: "Pancake/Waffle", sides: [], alt: "", notes: [] }],
  }, "2026-11", "Osborn", novemberClosureOcr);
  assert.deepEqual(Object.keys(result.days), ["2026-11-18"]);
});

test("still rejects a missing real meal alongside November closures", () => {
  assert.throws(() => validateMenu({
    month: "2026-11",
    days: [{ date: "2026-11-17", title: "Cavatappi Pasta", sides: [], alt: "", notes: [] }],
  }, "2026-11", "Osborn", novemberClosureOcr), /omitted populated lunch dates: 2026-11-18$/);
});

test("recognizes the shortened Piazza label used on November pizza Fridays", () => {
  const result = validateMenu({
    month: "2026-11",
    days: [
      { date: "2026-11-13", title: "Pizza Day", sides: [], alt: "", notes: ["Piazza at Milton"] },
      { date: "2026-11-20", title: "Pizza Day", sides: [], alt: "", notes: ["Piazza at Osborn"] },
    ],
  }, "2026-11", "Osborn", `CELL 2026-11-13 (Friday)
Piazza at Milton
CELL 2026-11-20 (Friday)
Piazza at Osborn`);
  assert.equal(result.days["2026-11-13"].title, "Cafeteria Pizza Day");
  assert.equal(result.days["2026-11-20"].title, "Piazza Pizza Day");
  assert.deepEqual(result.days["2026-11-20"].notes, []);
});

test("classifies pizza Fridays for the selected school and removes the usual choice", () => {
  const result = validateMenu(
    {
      month: "2026-09",
      days: [
        {
          date: "2026-09-11",
          title: "Pizza Day",
          sides: ["Cheese or Pepperoni", "Garden Salad", "100% Fruit Juice", "Hormone Free Milk"],
          alt: "",
          notes: ["Piazza Pizza at Milton", "Local Jersey Farm produce"],
        },
        {
          date: "2026-09-18",
          title: "Pizza Day",
          sides: ["Cheese or Pepperoni", "Caesar Salad"],
          alt: "",
          notes: [],
        },
      ],
    },
    "2026-09",
    "Osborn",
    `CELL 2026-09-11 (Friday)
Piazza Pizza at Milton
CELL 2026-09-18 (Friday)
Piazza Pizza at Osborn`,
  );
  assert.deepEqual(result.days["2026-09-11"], {
    title: "Cafeteria Pizza Day",
    sides: ["Garden Salad"],
    alt: "",
    notes: [],
  });
  assert.deepEqual(result.days["2026-09-18"], {
    title: "Piazza Pizza Day",
    sides: ["Caesar Salad"],
    alt: "",
    notes: [],
  });
});

test("emits valid all-day calendar boundaries and escaped content", () => {
  const ics = menuToIcs(
    {
      month: "2026-09",
      days: {
        "2026-09-01": {
          title: "Tacos, Chicken",
          sides: ["Corn"],
          alt: "PBJ",
          notes: ["Welcome; back"],
        },
      },
    },
    new Date("2026-09-01T12:00:00Z"),
  );
  assert.match(ics, /DTSTART;VALUE=DATE:20260901/);
  assert.match(ics, /DTEND;VALUE=DATE:20260902/);
  assert.match(ics, /SUMMARY:Tacos\\, Chicken/);
  assert.match(ics, /DESCRIPTION:Sides: Corn\\nAlternate: PBJ\\nWelcome\\; back/);
  assert.ok(ics.endsWith("END:VCALENDAR\r\n"));
});

test("merges monthly menus into one chronologically ordered feed", () => {
  const september = {
    month: "2026-09",
    school: "Osborn",
    source: { generated_at: "2026-09-01T12:00:00Z" },
    days: {
      "2026-09-30": { title: "Pasta", sides: [], alt: "", notes: [] },
    },
  };
  const october = {
    month: "2026-10",
    school: "Osborn",
    source: { generated_at: "2026-09-28T12:00:00Z" },
    days: {
      "2026-10-01": { title: "Tacos", sides: [], alt: "", notes: [] },
    },
  };

  const rolling = mergeMenus([october, september]);
  assert.deepEqual(rolling.months.map((menu) => menu.month), ["2026-09", "2026-10"]);
  assert.equal(rolling.generated_at, "2026-09-28T12:00:00Z");
  const ics = menuToIcs(rolling, new Date(rolling.generated_at));
  assert.match(ics, /DTSTART;VALUE=DATE:20260930/);
  assert.match(ics, /DTSTART;VALUE=DATE:20261001/);
  assert.ok(ics.indexOf("20260930") < ics.indexOf("20261001"));
});

test("rejects duplicate months in a rolling feed", () => {
  const menu = { month: "2026-09", school: "Osborn", days: {} };
  assert.throws(() => mergeMenus([menu, menu]), /Duplicate menu month/);
});

test("landing page defaults to the current month and navigates adjacent menus", async () => {
  const html = readFileSync(new URL("../docs/index.html", import.meta.url), "utf8");
  const script = html.match(/<script>([\s\S]*?)<\/script>/)?.[1];
  assert.ok(script, "expected an inline landing-page script");

  const menu = JSON.parse(
    readFileSync(new URL("../docs/rye-lunch-2026-09.json", import.meta.url), "utf8"),
  );
  const feed = mergeMenus([menu, {
    month: "2026-10",
    school: "Osborn",
    source: { ...menu.source, generated_at: "2026-09-30T12:00:00Z" },
    days: {
      "2026-10-01": { title: "Tacos", sides: [], alt: "", notes: [] },
    },
  }]);
  const daySchedule = readFileSync(
    new URL("../docs/osborn-day-schedule.ics", import.meta.url),
    "utf8",
  );
  const elements = new Map(
    ["#calendar", "#month", "#last-updated", "#source-link", "#previous-month", "#next-month"]
      .map((selector) => [selector, {
        href: "",
        innerHTML: "",
        textContent: "",
        disabled: false,
        addEventListener(type, listener) { this[type] = listener; },
      }]),
  );
  class FixedDate extends Date {
    constructor(...args) {
      super(...(args.length ? args : ["2026-10-01T12:00:00-04:00"]));
    }
  }

  vm.runInNewContext(script, {
    console,
    Date: FixedDate,
    document: { title: "", querySelector: (selector) => elements.get(selector) },
    fetch: async (url) => ({
      ok: true,
      json: async () => feed,
      text: async () => (url === "osborn-day-schedule.ics" ? daySchedule : ""),
    }),
    Intl,
  });
  await new Promise((resolve) => setImmediate(resolve));

  assert.equal(elements.get("#month").textContent, "October 2026");
  assert.match(elements.get("#calendar").innerHTML, /Thursday, October 1(?:, Day 5)?: Tacos/);
  assert.equal(elements.get("#previous-month").disabled, false);
  assert.equal(elements.get("#next-month").disabled, true);

  elements.get("#previous-month").click();
  assert.equal(elements.get("#month").textContent, "September 2026");
  assert.match(elements.get("#calendar").innerHTML, /cycle-day">Day 4</);
  assert.match(elements.get("#calendar").innerHTML, /Friday, September 11, Day 4/);
  assert.equal(elements.get("#previous-month").disabled, true);
  assert.equal(elements.get("#next-month").disabled, false);
});
