#!/usr/bin/env node
/**
 * Renders the repository OG image from tools/og/og.html.
 *
 * Usage:
 *   npm run og-image
 *
 * Requires Playwright with Chromium installed:
 *   npm install
 *   npx playwright install chromium
 */

import { mkdir } from 'node:fs/promises';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { chromium } from 'playwright';

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, '../..');
const output = join(root, 'docs', 'og-image.png');

async function main() {
  await mkdir(dirname(output), { recursive: true });

  let browser;
  try {
    browser = await chromium.launch();
  } catch (error) {
    console.error(
      'Could not launch Chromium. Run: npm install && npx playwright install chromium',
    );
    throw error;
  }

  try {
    const page = await browser.newPage({
      viewport: { width: 1280, height: 640 },
      deviceScaleFactor: 1.5,
    });
    await page.goto(pathToFileURL(join(here, 'og.html')).href, {
      waitUntil: 'load',
    });
    await page.evaluate(() => document.fonts.ready);
    await page.waitForTimeout(150);
    await page.screenshot({ path: output });
    await page.close();
    console.log(`og image    ${output}`);
  } finally {
    await browser.close();
  }
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
