// 26 真实底图浏览器验证脚本；凭据与 key 均从环境变量读取，不写入仓库。
// 用法：VMS_ADMIN_USER=... VMS_ADMIN_PASS=... OUT_DIR=<证据目录> node 26-live-run.mjs
// 前置：web/.env.local 配置真实天地图 key；Vite dev 以 VMS_API_TARGET 指向运行中的 server。
import { chromium } from '@playwright/test';
import fs from 'node:fs';
const outDir = process.env.OUT_DIR;
const base = process.env.VITE_BASE ?? 'http://127.0.0.1:5173';
const browser = await chromium.launch({ headless: true });
const context = await browser.newContext({ viewport: { width: 1440, height: 900 }, locale: 'zh-CN' });
const page = await context.newPage();
const redact = u => u.replace(/tk=[^&]+/g, 'tk=<redacted>');
const tiles = [], failures = [], consoleErrors = [];
page.on('response', r => { const u = r.url(); if (u.includes('tianditu.gov.cn')) tiles.push({ url: redact(u), status: r.status(), ct: r.headers()['content-type'] || '' }); });
page.on('requestfailed', r => { if (r.url().includes('tianditu.gov.cn')) failures.push({ url: redact(r.url()), error: r.failure()?.errorText }); });
page.on('console', m => { if (m.type() === 'error') consoleErrors.push(m.text().slice(0, 200)); });
await page.goto(base + '/login', { waitUntil: 'domcontentloaded' });
await page.fill('input[name=username]', process.env.VMS_ADMIN_USER);
await page.fill('input[name=password]', process.env.VMS_ADMIN_PASS);
await page.click('[data-testid=login-submit]');
await page.waitForURL(base + '/', { timeout: 30000 });
await page.waitForSelector('[data-testid=monitor-map-attribution]', { timeout: 30000 });
await page.waitForTimeout(12000);
const attribution = await page.locator('[data-testid=monitor-map-attribution]').innerText();
const olViewports = await page.locator('.ol-viewport').count();
await page.screenshot({ path: outDir + '/26-live-basemap.png' });
const result = {
  browser: await browser.version(), url: page.url(), title: await page.title(), attribution,
  map_ol_viewport_count: olViewports,
  vec_requests: tiles.filter(t => t.url.includes('/vec_w/')).length,
  cva_requests: tiles.filter(t => t.url.includes('/cva_w/')).length,
  vec_ok_image: tiles.filter(t => t.url.includes('/vec_w/') && t.status === 200 && String(t.ct).startsWith('image')).length,
  cva_ok_image: tiles.filter(t => t.url.includes('/cva_w/') && t.status === 200 && String(t.ct).startsWith('image')).length,
  failures, console_errors: consoleErrors.slice(0, 10), sample_tiles: tiles.slice(0, 8),
  captured_at: new Date().toISOString(),
};
fs.writeFileSync(outDir + '/26-live-result.json', JSON.stringify(result, null, 2));
console.log(JSON.stringify({ ...result, sample_tiles: undefined }, null, 2));
await browser.close();
