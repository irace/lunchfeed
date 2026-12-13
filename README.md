# Lunchfeed

Lunchfeed fetches the public Rye City School District elementary lunch menu,
uses local OCR plus free OpenRouter text models to turn the calendar into
structured data, and publishes static JSON and iCalendar files for Home Assistant.

**Bearfeed** is the native iOS 27 app for Osborn’s calendar, lunch menu, and
family specials. See the [Bearfeed guide](ios/README.md) for usage and Xcode setup.

The district publishes the menu as a PDF with an image preview. Lunchfeed runs local Tesseract OCR
on separately labeled calendar cells, then sends only the resulting text to the
free model. This prevents blank calendar cells from shifting neighboring dates.

## Local setup

Requirements:

- Node.js 24 or newer
- An `OPENROUTER_API_KEY`

```sh
npm install
cp .env.example .env
# Add your OpenRouter key to .env. Never commit this file.
npm run discover -- --month current
npm run build -- --month current
npm run fetch:days
npm run fetch:school-calendar
npm run build:school-calendar
```

Set `OSBORN_SCHOOL_CALENDAR_URL` in `.env` to the Osborn PTO iCalendar
subscription URL before running `fetch:school-calendar`.

By default Lunchfeed tries Gemma, then OpenRouter's free-model router,
allowing each model up to ten minutes before moving to the next one if its
provider is unavailable. Set `OPENROUTER_MODELS` to a comma-separated fallback
list, or `OPENROUTER_MODEL` to use one model. The final `openrouter/free` fallback
selects an available free model that supports JSON output. Local builds and
Actions share the same defaults.
Lunchfeed refuses any model identifier that could incur inference charges.
Generated files land in `docs/`:

- `rye-lunch-YYYY-MM.json` and `.ics` for individual months and history
- `rye-lunch-latest.json` and `.ics` rolling across the available current and next month
- `osborn-day-schedule.ics` for the six-day cycle shown on the landing page
- `osborn-school-calendar.ics` for Osborn PTO events, including holidays and early dismissals

`SCHOOL_NAME` defaults to `Osborn`. On pizza Fridays, the event title is
`Piazza Pizza Day` only when that school gets Piazza takeout; all other pizza
Fridays are titled `Cafeteria Pizza Day`. The usual cheese-or-pepperoni choice
is intentionally omitted from the announcement title.

Useful options:

```sh
npm run build -- --month 2026-09
npm run build -- --month next --if-missing --allow-unpublished
npm run build -- --out-dir /tmp/lunchfeed-output
```

`--allow-unpublished` makes an early scheduled check succeed without output;
`--if-missing` prevents repeat model calls after a month's artifact exists.

## Import a lunch menu

Use a manual import if the automatic checks cannot find the month's menu on
either the district or the Midland PTO site.

1. Open [Rye Schools Food Service](https://www.ryeschools.org/departments/food-service)
   in a browser, expand **Elementary School Lunch Menu**, and copy the PDF link.
2. In GitHub Actions, open [Import lunch menu](https://github.com/irace/lunchfeed/actions/workflows/import-menu.yml)
   and choose **Run workflow** on `main`.
3. Enter the month as `YYYY-MM`, paste the PDF link, and run the workflow.
   It verifies the month printed on the menu, validates the result, then publishes
   the monthly and rolling feeds. You can run it again to replace a corrected menu.

If the link fails, download the menu and import it locally. Accepts PDF,
PNG, JPEG, and WebP. PDF imports need Poppler (`brew install poppler` on macOS).
For a screenshot, include the full menu with its month and year visible.

```sh
npm run build -- --month 2027-01 --asset-file /path/to/menu.pdf
```

Review the changed menu artifacts under `docs/`, then commit and push them to
`main` to deploy. You can also use `--asset-url` with a public HTTPS link locally.

## GitHub Actions and Pages

1. Create a public GitHub repository from this directory so Actions and Pages
   stay within GitHub's free public-repository offering.
2. Create an OpenRouter API key and add it as the `OPENROUTER_API_KEY` Actions
   repository secret. Add the Osborn PTO subscription URL as the
   `OSBORN_SCHOOL_CALENDAR_URL` Actions repository secret.
3. In **Settings > Pages**, choose **GitHub Actions** as the source.
4. Run **Build lunch calendar** manually once, or wait for its daily check.

The workflow tries to refresh the Osborn day-cycle ICS daily and shows its
`Day 1` through `Day 6` labels on the landing-page calendar. If the refresh
fails or returns an incomplete schedule, the workflow warns and keeps the saved
ICS if it contains cycle days for every month of the current school year
(September through June). Without a usable saved schedule the refresh fails.

The workflow also mirrors the Osborn PTO calendar as raw ICS at
[osborn-school-calendar.ics](https://irace.me/lunchfeed/osborn-school-calendar.ics).
It keeps the last usable file if the source is unavailable or returns invalid
data. The workflow reuses the cached file when only the PTO's generated
calendar ID and download timestamps change.
The same workflow reads the saved ICS and publishes the categorized
[osborn-school-calendar.json](https://irace.me/lunchfeed/osborn-school-calendar.json)
feed for Bearfeed. Version 2 includes a `grades` array on every event, with
codes from `K` through `5` extracted from explicit title references. An empty
array leaves the event visible to all grades. Edit the ordered title rules in
[`src/school-calendar-categories.mjs`](src/school-calendar-categories.mjs) to
recategorize events. Keep category IDs stable because Bearfeed saves visibility
preferences against them. A push that changes the rules on `main` runs the
workflow. The JSON preserves all active events in the PTO feed, with unmatched
titles under **Other**. All-day and timed events use Eastern school dates and
an exclusive end date. Open-ended recurring series are expanded across the
previous, current, and following school years.

The workflow checks both the current and next month's menu, calls a free model
only after a correctly dated asset appears, and skips processing when that
month's artifact already exists. When the district page is unavailable or lacks
the requested month, Lunchfeed looks for the district's elementary PDF on the
[Midland PTO homepage](https://midlandpto.membershiptoolkit.com/) and verifies
the month and year printed in the PDF before publishing.
The stable JSON and ICS files merge whichever of those two monthly artifacts
are available. Changes are committed and `docs/` is deployed to Pages. A failed
automatic menu refresh records a warning and still publishes calendar updates.
The next scheduled run retries missing menus.
By default, each run tries up to two free model options with a ten-minute timeout
per attempt.

[Check next week's lunch menu](https://github.com/irace/lunchfeed/actions/workflows/check-menu.yml)
runs on Fridays. It reports a failure once per scheduled week if the Osborn
calendar shows a regular school day the following week and the feed has no
lunches for that week. Turn on GitHub Actions failure notifications to receive
the reminder.

## Home Assistant

Add the published URL ending in `rye-lunch-latest.ics` to Home Assistant's
iCalendar/ICS calendar integration. If its entity is `calendar.rye_lunch`, a
morning automation can fetch today's event like this:

```yaml
- action: calendar.get_events
  target:
    entity_id: calendar.rye_lunch
  data:
    start_date_time: "{{ today_at() }}"
    duration:
      days: 1
  response_variable: lunch_agenda

- variables:
    lunch_events: >-
      {{ lunch_agenda.get('calendar.rye_lunch', {}).get('events', []) }}
    lunch_event: "{{ lunch_events[0] if lunch_events else {} }}"
    lunch_title: "{{ lunch_event.get('summary', '') }}"
    lunch_line: "{{ lunch_title if lunch_title else 'Not available' }}"
```

Use `lunch_line` in the existing announcement prompt.
