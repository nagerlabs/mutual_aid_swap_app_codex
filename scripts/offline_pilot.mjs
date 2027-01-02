// Run from the repository after a normal web build. The local server
// substitutes a first-frame marker for Firebase/Flutter startup.
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { createRequire } from 'node:module';
import { readFile, mkdir } from 'node:fs/promises';
import { extname, resolve, sep } from 'node:path';

const { chromium } = createRequire(import.meta.url)('playwright-core');
const root = resolve('build/web');
const screenshots = resolve('build/offline-pilot');
await mkdir(screenshots, { recursive: true });
const mime = {
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.css': 'text/css',
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript',
  '.json': 'application/json',
};
let startup = 'ok';
let networkTitle = 'fresh';
const server = createServer(async (req, res) => {
  res.setHeader('Cache-Control', 'no-cache');
  const path = new URL(req.url, 'http://127.0.0.1').pathname;
  if (path === '/seed') {
    res
      .writeHead(200, { 'Content-Type': 'text/html' })
      .end('<title>Setup</title>');
    return;
  }
  if (path === '/flutter_bootstrap.js') {
    res.writeHead(startup === 'error' ? 503 : 200, {
      'Content-Type': mime['.js'],
      'Cache-Control': 'no-store',
    });
    res.end(
      startup === 'ok'
        ? "window.dispatchEvent(new Event('flutter-first-frame'));"
        : '',
    );
    return;
  }
  const route =
    path === '/'
      ? '/index.html'
      : ['/get', '/invite'].includes(path)
        ? '/landing.html'
        : path;
  const file = resolve(root, '.' + route);
  if (!file.startsWith(root + sep)) {
    res.writeHead(403).end();
    return;
  }
  try {
    const data = await readFile(file);
    res.writeHead(200, {
      'Content-Type': mime[extname(file)] || 'application/octet-stream',
      'X-Pilot': networkTitle,
    });
    res.end(data);
  } catch {
    res.writeHead(404).end();
  }
});
await new Promise((ok) => server.listen(0, '127.0.0.1', ok));
const origin = 'http://127.0.0.1:' + server.address().port;
const pass = (label) => console.log('PASS', label);
let browser;
try {
  browser = await chromium.launch({ channel: 'chrome', headless: true });
  const context = await browser.newContext({
    locale: 'en',
    serviceWorkers: 'allow',
    reducedMotion: 'reduce',
  });
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', (e) => errors.push(e.message));
  page.setDefaultTimeout(7500);
  await page.goto(origin + '/seed');
  await page.evaluate(async () => {
    const prior = await caches.open('elver-shell-v1');
    await prior.put('/?code=obsolete', new Response('old'));
    await caches.open('other-app');
  });
  await page.goto(origin + '/get');
  await page.waitForFunction(() => navigator.serviceWorker.controller !== null);
  const keys = await page.evaluate(() => caches.keys());
  assert.ok(keys.includes('other-app'));
  assert.ok(!keys.includes('elver-shell-v1'));
  const current = keys.find((k) => k.startsWith('elver-shell-'));
  assert.ok(current);
  const cached = async () =>
    page.evaluate(
      async (key) =>
        (await (await caches.open(key)).keys())
          .map((r) => new URL(r.url))
          .map((u) => u.pathname + u.search),
      current,
    );
  const initial = await cached();
  assert.ok(initial.includes('/') && initial.includes('/get'));
  assert.ok(initial.includes('/assets/assets/illustrations/street.jpg'));
  pass('Elver migration preserves other caches');
  networkTitle = 'updated';
  const online = await page.goto(origin + '/?listing=example&ref=pilot');
  assert.equal(online.headers()['x-pilot'], 'updated');
  await page.locator('#elver-loading').waitFor({ state: 'detached' });
  await page.goto(origin + '/invite?community=local&code=private&lang=tr');
  await page.evaluate(async () => {
    await fetch('/manifest.json?code=private');
    await fetch('/icons/Icon-192.png?listing=private');
  });
  assert.deepEqual((await cached()).sort(), initial.sort());
  pass('network first and no query-bearing cache keys');
  await context.setOffline(true);
  for (const [lang, width, dark, label] of [
    ['tr', 390, false, 'Tekrar dene'],
    ['nl', 375, true, 'Opnieuw proberen'],
    ['de', 350, true, 'Erneut versuchen'],
    ['en', 1200, false, 'Try again'],
  ]) {
    await page.setViewportSize({ width, height: 720 });
    await page.emulateMedia({ colorScheme: dark ? 'dark' : 'light' });
    const invite =
      origin + '/invite?community=local&code=A%2BB&ref=pilot&lang=' + lang;
    await page.goto(invite);
    const link = page.locator('#openApp');
    const target = new URL(await link.getAttribute('href'), origin);
    assert.deepEqual(Object.fromEntries(target.searchParams), {
      lang,
      community: 'local',
      code: 'A+B',
      ref: 'pilot',
    });
    await link.click();
    const retry = page.getByRole('button', { name: label });
    await retry.waitFor();
    assert.equal(page.url(), target.href);
    await page.keyboard.press('Tab');
    assert.ok(await retry.evaluate((b) => b === document.activeElement));
    await page.keyboard.press('Enter');
    await retry.waitFor();
    assert.ok(
      await page.evaluate(
        () => document.documentElement.scrollWidth <= innerWidth,
      ),
    );
    await page.screenshot({ path: resolve(screenshots, lang + '.png') });
    pass(lang + ' cached invitation, offline retry and keyboard');
  }
  const before = page.url();
  await Promise.all([page.waitForNavigation(), context.setOffline(false)]);
  await page.locator('#elver-loading').waitFor({ state: 'detached' });
  assert.equal(page.url(), before);
  await page.evaluate(() => {
    window.dispatchEvent(new Event('offline'));
    window.dispatchEvent(new Event('online'));
  });
  assert.equal(await page.locator('#elver-loading').count(), 0);
  pass('online recovery preserves destination and stops after first frame');
  startup = 'error';
  await page.goto(origin + '/?lang=de');
  await page.getByRole('button', { name: 'Erneut versuchen' }).waitFor();
  startup = 'ok';
  await page.getByRole('button', { name: 'Erneut versuchen' }).click();
  await page.locator('#elver-loading').waitFor({ state: 'detached' });
  pass('bootstrap error and manual retry');
  startup = 'stall';
  await page.clock.install();
  await page.goto(origin + '/?lang=constructor');
  await page.clock.fastForward(16000);
  await page.getByRole('button', { name: 'Try again' }).waitFor();
  assert.ok((await cached()).every((path) => !path.includes('?')));
  assert.deepEqual(errors, []);
  pass('stalled startup and unsupported language fallback');
} finally {
  await browser?.close();
  server.close();
}
