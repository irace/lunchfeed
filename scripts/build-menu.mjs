#!/usr/bin/env node
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  DEFAULT_SCHOOL,
  DEFAULT_MODELS,
  FOOD_SERVICE_URL,
  MIDLAND_PTO_URL,
  MenuNotPublishedError,
  findElementaryMenuAsset,
  findPtoMenuAsset,
  isFreeOpenRouterModel,
  mergeMenus,
  menuToIcs,
  ocrMenuImages,
  requireImageMimeType,
  resolveMonth,
  structureMenuWithFallback,
  validateMenu,
} from "../src/lunchfeed.mjs";

function writeRollingArtifacts(outputDirectory, now = new Date()) {
  const monthNames = [resolveMonth("current", now), resolveMonth("next", now)];
  const menus = monthNames
    .map((month) => join(outputDirectory, `rye-lunch-${month}.json`))
    .filter((path) => existsSync(path))
    .map((path) => JSON.parse(readFileSync(path, "utf8")));
  if (menus.length === 0) {
    console.log("No current or upcoming monthly artifacts to publish.");
    return;
  }

  const rolling = mergeMenus(menus);
  const generatedAt = rolling.generated_at ? new Date(rolling.generated_at) : now;
  for (const [name, contents] of [
    ["rye-lunch-latest.json", `${JSON.stringify(rolling, null, 2)}\n`],
    ["rye-lunch-latest.ics", menuToIcs(rolling, generatedAt)],
  ]) {
    const path = join(outputDirectory, name);
    writeFileSync(path, contents, "utf8");
    console.log(`Wrote ${path}`);
  }
}

function parseArgs(argv) {
  const options = {
    month: "current",
    outputDirectory: "docs",
    sourceUrl: FOOD_SERVICE_URL,
    discoverOnly: false,
    ifMissing: false,
    allowUnpublished: false,
  };
  const valueOptions = {
    "--month": "month",
    "--out-dir": "outputDirectory",
    "--source-url": "sourceUrl",
    "--asset-url": "assetUrl",
    "--asset-file": "assetFile",
  };
  for (let index = 0; index < argv.length; index += 1) {
    const argument = argv[index];
    if (Object.hasOwn(valueOptions, argument)) {
      const value = argv[++index];
      if (!value || value.startsWith("--")) throw new Error(`${argument} requires a value`);
      options[valueOptions[argument]] = value;
    } else if (argument === "--discover-only") options.discoverOnly = true;
    else if (argument === "--if-missing") options.ifMissing = true;
    else if (argument === "--allow-unpublished") options.allowUnpublished = true;
    else throw new Error(`Unknown argument: ${argument}`);
  }
  if (options.assetUrl && options.assetFile) throw new Error("Use either --asset-url or --asset-file");
  if ((options.assetUrl || options.assetFile) && !/^\d{4}-(0[1-9]|1[0-2])$/.test(options.month)) {
    throw new Error("Manual imports require --month YYYY-MM");
  }
  if (options.assetUrl) {
    const url = new URL(options.assetUrl);
    if (url.protocol !== "https:" || url.username || url.password) {
      throw new Error("--asset-url requires a public HTTPS URL");
    }
    options.assetUrl = url.href;
  }
  return options;
}

async function fetchOk(url, headers = {}) {
  const response = await fetch(url, {
    headers: {
      "user-agent": "lunchfeed/1.0 (+monthly school menu calendar)",
      ...headers,
    },
    signal: AbortSignal.timeout(30_000),
  });
  if (!response.ok) throw new Error(`GET ${url} failed: ${response.status}`);
  return response;
}

async function discoverMenu(month, pageUrl) {
  let districtError;
  try {
    const html = await (await fetchOk(pageUrl)).text();
    return { ...findElementaryMenuAsset(html, pageUrl, month), pageUrl };
  } catch (error) {
    if (pageUrl !== FOOD_SERVICE_URL) throw error;
    districtError = error;
  }

  try {
    const html = await (await fetchOk(MIDLAND_PTO_URL)).text();
    return { ...findPtoMenuAsset(html, month), pageUrl: MIDLAND_PTO_URL };
  } catch (ptoError) {
    if (districtError instanceof MenuNotPublishedError) throw districtError;
    throw new Error(
      `District menu lookup: ${districtError.message}\nMidland PTO lookup: ${ptoError.message}`,
      { cause: districtError },
    );
  }
}

function manualAssetType(buffer) {
  if (buffer.subarray(0, 5).toString() === "%PDF-") return "application/pdf";
  if (buffer.subarray(0, 3).equals(Buffer.from([0xff, 0xd8, 0xff]))) return "image/jpeg";
  if (buffer.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]))) {
    return "image/png";
  }
  if (buffer.subarray(0, 4).toString() === "RIFF" && buffer.subarray(8, 12).toString() === "WEBP") {
    return "image/webp";
  }
  throw new Error("Menu must be a PDF, PNG, JPEG, or WebP file");
}

function renderPdf(buffer) {
  const directory = mkdtempSync(join(tmpdir(), "lunchfeed-pdf-"));
  try {
    const input = join(directory, "menu.pdf");
    writeFileSync(input, buffer);
    try {
      execFileSync("pdftoppm", ["-png", "-r", "180", "-l", "13", input, join(directory, "page")], {
        timeout: 30_000,
        stdio: ["ignore", "ignore", "pipe"],
      });
    } catch (error) {
      if (error.code === "ENOENT") throw new Error("Install Poppler (pdftoppm) to import a PDF");
      throw new Error("Could not render the menu PDF", { cause: error });
    }
    const pages = readdirSync(directory).filter((name) => /^page-\d+\.png$/.test(name))
      .sort((left, right) => left.localeCompare(right, undefined, { numeric: true }));
    if (!pages.length || pages.length > 12) throw new Error("Menu PDF must have 1 to 12 pages");
    return pages.map((page) => ({
      buffer: readFileSync(join(directory, page)),
      mimeType: "image/png",
    }));
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}

async function main() {
  const options = parseArgs(process.argv.slice(2));
  const month = resolveMonth(options.month);
  const historicalJson = join(options.outputDirectory, `rye-lunch-${month}.json`);
  if (options.ifMissing && existsSync(historicalJson)) {
    console.log(`${historicalJson} already exists; nothing to do.`);
    writeRollingArtifacts(options.outputDirectory);
    return;
  }

  const manual = Boolean(options.assetUrl || options.assetFile);
  let assetUrl = options.assetUrl;
  let pageUrl = options.sourceUrl;
  let acceptsPdf = manual;
  if (!manual) {
    try {
      const asset = await discoverMenu(month, pageUrl);
      assetUrl = asset.url;
      pageUrl = asset.pageUrl;
      acceptsPdf = asset.kind === "pdf";
    } catch (error) {
      if (!(options.allowUnpublished && error instanceof MenuNotPublishedError)) throw error;
      console.log(error.message);
      writeRollingArtifacts(options.outputDirectory);
      return;
    }
  }
  if (pageUrl === MIDLAND_PTO_URL) console.log("Found the district PDF on the Midland PTO site.");
  console.log(`${month}: ${assetUrl ?? "local menu file"}`);
  if (options.discoverOnly) return;

  const accept = "image/webp,image/png,image/jpeg,image/*;q=0.8";
  const assetResponse = assetUrl && await fetchOk(assetUrl, {
    accept: acceptsPdf ? `application/pdf,${accept}` : accept,
  });
  const discoveredMimeType = acceptsPdf ? undefined : requireImageMimeType(assetResponse);
  const buffer = assetResponse
    ? Buffer.from(await assetResponse.arrayBuffer())
    : readFileSync(options.assetFile);
  const mimeType = discoveredMimeType ?? manualAssetType(buffer);
  const isPdf = mimeType === "application/pdf";
  const images = isPdf ? renderPdf(buffer) : [{ buffer, mimeType }];
  const text = await ocrMenuImages(images, { month, verifyMonth: acceptsPdf });

  if (!process.env.OPENROUTER_API_KEY) throw new Error("OPENROUTER_API_KEY is required");
  const requestedModels = (process.env.OPENROUTER_MODELS || process.env.OPENROUTER_MODEL ||
    DEFAULT_MODELS.join(","))
    .split(",")
    .map((model) => model.trim())
    .filter(Boolean);
  for (const model of requestedModels) {
    if (!isFreeOpenRouterModel(model)) {
      throw new Error(
        `Refusing potentially paid OpenRouter model: ${model}. Use openrouter/free or a :free model.`,
      );
    }
  }
  const generatedAt = new Date();
  const school = process.env.SCHOOL_NAME || DEFAULT_SCHOOL;
  const result = await structureMenuWithFallback({
    apiKey: process.env.OPENROUTER_API_KEY,
    models: requestedModels,
    month,
    school,
    text,
  });
  const menu = validateMenu(result.data, month, school, text);
  const data = {
    month,
    school,
    source: {
      page_url: pageUrl,
      asset_url: assetUrl,
      asset_type: isPdf ? "pdf" : "image",
      asset_mime_type: mimeType,
      extraction: isPdf ? "pdf-ocr" : "image-ocr",
      requested_model: result.requestedModel,
      model: result.model,
      generated_at: generatedAt.toISOString(),
    },
    days: menu.days,
  };
  mkdirSync(options.outputDirectory, { recursive: true });
  for (const [name, contents] of [
    [`rye-lunch-${month}.json`, `${JSON.stringify(data, null, 2)}\n`],
    [`rye-lunch-${month}.ics`, menuToIcs(data, generatedAt)],
  ]) {
    const path = join(options.outputDirectory, name);
    writeFileSync(path, contents, "utf8");
    console.log(`Wrote ${path}`);
  }
  writeRollingArtifacts(options.outputDirectory);
}

try {
  await main();
} catch (error) {
  console.error(error.stack || error.message || String(error));
  process.exitCode = 1;
}
