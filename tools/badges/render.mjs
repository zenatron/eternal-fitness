// Renders the badge layers export.py hands over to PNGs with a transparent background.
// Run from the repo so Playwright resolves from its node_modules.
import { createRequire } from 'module';
import { readFileSync, mkdirSync } from 'fs';
import { join } from 'path';

const require = createRequire(join(process.cwd(), 'package.json'));
const { chromium } = require('playwright');

const job = JSON.parse(readFileSync(process.argv[2], 'utf8'));
mkdirSync(job.out, { recursive: true });
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: job.px, height: job.px }, deviceScaleFactor: 1 });
for (const item of job.items) {
  const svg = item.svg.replace(/<svg([^>]*?) width="[^"]*" height="[^"]*"/, `<svg$1 width="${job.px}" height="${job.px}"`);
  await page.setContent(`<html><body style="margin:0;background:transparent">${svg}</body></html>`);
  await page.locator('svg').first().screenshot({ path: join(job.out, `${item.name}.png`), omitBackground: true });
}
await browser.close();
