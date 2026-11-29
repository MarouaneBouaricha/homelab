// Exports every docs/diagrams/*.excalidraw to a PNG next to it (2x scale, white
// background), using Excalidraw's own renderer in a headless browser.
// Usage: task diagrams   (or: npm ci && node export.mjs [file.excalidraw ...])
// Runs offline: the page and fonts are served from node_modules, everything
// else is blocked. Uses the local Chrome; set BROWSER_CHANNEL=msedge for Edge.
import { readFile, writeFile, readdir } from "node:fs/promises";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";

const here = dirname(fileURLToPath(import.meta.url));
const diagrams = resolve(here, "../../docs/diagrams");
const dist = join(here, "node_modules/@excalidraw/utils/dist/prod");
const origin = "http://excalidraw.local/";
const scale = Number(process.env.SCALE ?? 2);

const files = process.argv.length > 2
  ? process.argv.slice(2).map((f) => resolve(f))
  : (await readdir(diagrams)).filter((f) => f.endsWith(".excalidraw")).map((f) => join(diagrams, f));

const browser = await chromium.launch({ channel: process.env.BROWSER_CHANNEL ?? "chrome" });
const page = await browser.newPage();
await page.route("**/*", async (route) => {
  const url = route.request().url();
  if (!url.startsWith(origin)) return route.abort();
  const path = decodeURIComponent(new URL(url).pathname.slice(1));
  if (path === "") return route.fulfill({ contentType: "text/html", body: "<!doctype html><body></body>" });
  const type = path.endsWith(".js") ? "text/javascript" : "font/ttf";
  route.fulfill({ contentType: type, body: await readFile(join(dist, path)) });
});
await page.goto(origin);
await page.evaluate(async (origin) => {
  window.EXCALIDRAW_ASSET_PATH = origin;
  window.ExcalidrawUtils = await import(origin + "index.js");
}, origin);

for (const file of files) {
  const scene = JSON.parse(await readFile(file, "utf8"));
  const png = await page.evaluate(async ({ scene, scale }) => {
    const blob = await window.ExcalidrawUtils.exportScene({
      type: "png",
      data: { elements: scene.elements.filter((e) => !e.isDeleted), files: scene.files ?? {} },
      config: { theme: "light", canvasBackgroundColor: "#ffffff", padding: 32, scale },
    });
    return [...new Uint8Array(await blob.arrayBuffer())];
  }, { scene, scale });
  const out = file.replace(/\.excalidraw$/, ".png");
  await writeFile(out, Buffer.from(png));
  console.log(`${out} (${png.length} bytes)`);
}
await browser.close();
