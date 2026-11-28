// Step 0 of docs/branding.md: extract the real brand values from g70.world.
// Run from the repo root: node scripts/brand/extract-brand.mjs
// Writes only into docs/brand/.
import { chromium } from 'playwright';
import fs from 'node:fs';

const URL = 'https://g70.world';
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
try {
  await page.goto(URL, { waitUntil: 'networkidle', timeout: 45000 });
} catch {
  // Pages with a looping video hero may never reach networkidle.
  await page.goto(URL, { waitUntil: 'load', timeout: 60000 });
  await page.waitForTimeout(5000);
}

const data = await page.evaluate(() => {
  const tally = (m, k) => m.set(k, (m.get(k) || 0) + 1);
  const bg = new Map(), fg = new Map(), fonts = new Map(), radii = new Map();
  document.querySelectorAll('body *').forEach(el => {
    const cs = getComputedStyle(el);
    if (cs.backgroundColor !== 'rgba(0, 0, 0, 0)') tally(bg, cs.backgroundColor);
    const hasText = [...el.childNodes].some(n => n.nodeType === 3 && n.textContent.trim());
    if (hasText) {
      tally(fg, cs.color);
      tally(fonts, `${cs.fontFamily} | ${cs.fontWeight} | ${cs.fontSize} | ${cs.lineHeight}`);
    }
    if (cs.borderRadius !== '0px') tally(radii, cs.borderRadius);
  });
  const top = (m, n = 15) => [...m.entries()].sort((a, b) => b[1] - a[1]).slice(0, n);
  const controls = [...document.querySelectorAll('a, button')].map(e => {
    const c = getComputedStyle(e);
    return { text: e.textContent.trim().slice(0, 40), bg: c.backgroundColor, color: c.color,
             radius: c.borderRadius, font: c.fontFamily, weight: c.fontWeight };
  }).filter(c => c.text).slice(0, 60);
  const cssVars = {};
  for (const sheet of document.styleSheets) {
    try {
      for (const rule of sheet.cssRules) {
        if (rule.style && rule.selectorText === ':root') {
          for (const p of rule.style) if (p.startsWith('--')) cssVars[p] = rule.style.getPropertyValue(p).trim();
        }
      }
    } catch { /* cross-origin sheet */ }
  }
  const heads = ['h1', 'h2', 'h3', 'p'].map(t => {
    const el = document.querySelector(t); if (!el) return null;
    const c = getComputedStyle(el);
    return { tag: t, font: c.fontFamily, size: c.fontSize, weight: c.fontWeight, color: c.color };
  }).filter(Boolean);
  const logo = [...document.images].find(i => /logo/i.test(i.src))?.src ?? null;
  return { backgrounds: top(bg), textColors: top(fg), fonts: top(fonts), radii: top(radii, 8),
           controls, cssVars, headings: heads, logo,
           fontLinks: [...document.querySelectorAll('link[href*="font"], link[rel="preload"][as="font"]')].map(l => l.href) };
});

fs.writeFileSync('docs/brand/extracted.json', JSON.stringify(data, null, 2));
await page.screenshot({ path: 'docs/brand/home-top.png' });
await page.screenshot({ path: 'docs/brand/home-full.png', fullPage: true });
if (data.logo) {
  const res = await page.request.get(data.logo);
  fs.writeFileSync('docs/brand/logo-original.png', await res.body());
}
await browser.close();
console.log('wrote docs/brand/*');
