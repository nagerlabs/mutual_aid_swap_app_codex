// Run via firebase emulators:exec --project demo-elver --only auth,firestore.
// Requires a separate test/pilot_web.dart build in build/pilot, Playwright
// Core and Chrome. No credentials, real accounts or production writes.
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { createRequire } from 'node:module';
import { readFile } from 'node:fs/promises';
import { extname, resolve, sep } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';

const env = process.env;
assert.equal(env.GCLOUD_PROJECT, 'demo-elver');
for (const [address, port] of [
  [env.FIRESTORE_EMULATOR_HOST, 8080],
  [env.FIREBASE_AUTH_EMULATOR_HOST, 9099],
]) {
  assert.ok(['127.0.0.1:' + port, 'localhost:' + port].includes(address));
}
const require = createRequire(import.meta.url);
const { chromium } = require('playwright-core');
const root = resolve('build/pilot');
const types = {
  '.html': 'text/html',
  '.js': 'text/javascript',
  '.mjs': 'text/javascript',
  '.wasm': 'application/wasm',
  '.json': 'application/json',
  '.css': 'text/css',
  '.png': 'image/png',
  '.woff2': 'font/woff2',
  '.svg': 'image/svg+xml',
};
const server = createServer(async (req, res) => {
  const path = decodeURIComponent(
    new URL(req.url, 'http://127.0.0.1').pathname,
  );
  const file = resolve(root, '.' + (path === '/' ? '/index.html' : path));
  if (!file.startsWith(root + sep)) {
    res.writeHead(403).end();
    return;
  }
  try {
    const body = await readFile(file);
    res.writeHead(200, {
      'content-type': types[extname(file)] ?? 'application/octet-stream',
      'Cache-Control': 'no-store',
    });
    res.end(body);
  } catch {
    res.writeHead(404).end();
  }
});
await new Promise((ok) => server.listen(0, '127.0.0.1', ok));
const url = 'http://127.0.0.1:' + server.address().port + '/';
let browser;
const errors = [];
const report = (label) => console.log('PASS', label);
async function open(lang, width, theme = 'light') {
  const ctx = await browser.newContext({
    locale: lang === 'en' ? 'tr' : 'en',
    colorScheme: theme,
    viewport: { width, height: width > 600 ? 900 : 800 },
    serviceWorkers: 'block',
  });
  // Demo Auth and Firestore traffic must stay on loopback.
  await ctx.route(
    /^https?:\/\/(?:identitytoolkit|securetoken|firestore)\.googleapis\.com\//,
    (route) => route.abort(),
  );
  const page = await ctx.newPage();
  page.on('pageerror', (e) => {
    errors.push(e.message);
    console.log('PAGE ERROR', lang, e.message.slice(0, 200));
  });
  page.on('console', (m) => {
    if (/FlutterError:|overflowed by|Uncaught async error/.test(m.text()))
      errors.push(m.text().slice(0, 200));
    if (env.ELVER_TRACE && m.type() === 'error')
      console.log('console', lang, m.text().slice(0, 150));
  });
  page.on('requestfailed', (r) => {
    if (env.ELVER_TRACE)
      console.log(
        'resource',
        new URL(r.url()).hostname,
        r.failure()?.errorText,
      );
  });
  await page.goto(url + 'landing.html?ref=pilot', {
    waitUntil: 'domcontentloaded',
  });
  const link = page.locator('#openApp');
  const button = page.locator('#langs button[lang="' + lang + '"]');
  await button.focus();
  await page.keyboard.press('Enter');
  assert.equal(await button.getAttribute('aria-current'), 'true');
  assert.ok(await button.evaluate((b) => b === document.activeElement));
  assert.equal(new URL(page.url()).searchParams.get('lang'), lang);
  const target = '/?ref=pilot&lang=' + lang;
  assert.equal(await link.getAttribute('href'), target);
  await page.screenshot({ path: resolve(root, 'invite-' + lang + '.png') });
  assert.ok(
    await page.evaluate(
      () => document.documentElement.scrollWidth <= innerWidth,
    ),
  );
  await link.focus();
  await page.keyboard.press('Enter');
  await page.waitForURL(new URL(target, url).href);
  report(lang + ' keyboard invitation and landing width');
  await page.waitForFunction(
    () => typeof window.elverPilot === 'function',
    null,
    { timeout: 35000 },
  );
  const run = async (op, values = {}) => {
    const result = await page.evaluate(
      async (command) =>
        JSON.parse(await window.elverPilot(JSON.stringify(command))),
      { op, ...values },
    );
    if (result.error) throw new Error(lang + ' ' + op + ': ' + result.error);
    return result.value;
  };
  const wait = async (op, values = {}, expect = true) => {
    for (let i = 0; i < 60; i++) {
      if ((await run(op, values)) === expect) return;
      await delay(200);
    }
    throw new Error(lang + ' ' + op + ' did not reach ' + expect);
  };
  assert.equal(await run('language'), lang);
  await wait('online');
  await page.locator('#elver-loading').waitFor({ state: 'detached' });
  return { ctx, page, run, wait, uid: await run('who') };
}
async function capture(client, name) {
  await client.page.keyboard.press('Tab');
  await delay(600);
  await client.page.screenshot({ path: resolve(root, name + '.png') });
}
async function denied(action) {
  await assert.rejects(action, /permission-denied/);
}
try {
  browser = await chromium.launch({ channel: 'chrome', headless: true });
  const a = await open('en', 1340);
  await capture(a, 'desktop');
  const [b, c] = await Promise.all([open('tr', 390), open('de', 350, 'dark')]);
  assert.equal(new Set([a.uid, b.uid, c.uid]).size, 3);
  report('three separate Chrome sessions');
  await Promise.all([capture(b, 'mobile'), capture(c, 'dark')]);
  // A second tab shares the signed-in identity, not Dart memory.
  const second = await b.ctx.newPage();
  second.on('pageerror', (e) => {
    errors.push(e.message);
    console.log('PAGE ERROR second', e.message.slice(0, 200));
  });
  second.on('console', (m) => {
    if (env.ELVER_TRACE && m.type() === 'error')
      console.log('second', m.text().slice(0, 220));
  });
  await second.goto(url + '?ref=pilot&lang=tr&session=resume', {
    waitUntil: 'domcontentloaded',
  });
  await second.waitForFunction(() => typeof window.elverPilot === 'function');
  const remote = (op) =>
    second.evaluate(
      async (command) => {
        const result = JSON.parse(
          await window.elverPilot(JSON.stringify(command)),
        );
        if (result.error) throw new Error(result.error);
        return result.value;
      },
      { op, peer: a.uid },
    );
  assert.equal(await remote('who'), b.uid);
  const id = await a.run('create', { title: 'Bicycle repair on Saturday' });
  await b.wait('visible', { id });
  const app = await b.run('apply', { id, peer: a.uid });
  assert.equal(await a.run('accept', { id: app }), 'selected');
  await b.wait('status', { id: app }, 'active');
  await b.run('meet', { id: app });
  assert.equal(await a.run('readMeeting', { id: app }), 'Central Station');
  report('listing, application, selection and meeting');
  await a.run('finish', { id: app });
  await b.wait('status', { id: app }, 'completed');
  await denied(b.run('meet', { id: app }));
  for (const [who, peer] of [
    [a, b],
    [b, a],
  ]) {
    await who.run('rate', { id: app, listing: id, peer: peer.uid });
    assert.equal(await peer.run('received', { id: app, peer: who.uid }), true);
  }
  await b.run('reopen', { id: app });
  await a.run('approve', { id: app });
  await b.run('meet', { id: app });
  report('archive blocks writes, reciprocal ratings and consent to reopen');
  const race = await a.run('create', { title: 'One remaining place' });
  const apps = await Promise.all(
    [b, c].map((x) => x.run('apply', { id: race, peer: a.uid })),
  );
  const decisions = await Promise.all(
    apps.map((id) => a.run('accept', { id })),
  );
  assert.deepEqual(decisions.sort(), ['full', 'selected']);
  const participants = await a.run('participants', { id: race });
  assert.equal(participants.length, 2);
  assert.ok(participants.includes(a.uid));
  for (const [i, actor] of [b, c].entries()) {
    const status = await actor.run('status', { id: apps[i] });
    assert.equal(status === 'active', participants.includes(actor.uid));
  }
  report('only one winner for the last place');
  const group = await a.run('create', {
    title: 'Neighbourhood walk',
    group: true,
  });
  const active = await b.run('apply', { id: group, peer: a.uid });
  const waiting = await c.run('apply', { id: group, peer: a.uid });
  await a.run('accept', { id: active });
  assert.equal(await a.run('cancel', { id: group }), true);
  await c.wait('status', { id: waiting }, 'not_selected');
  assert.equal(await b.run('read', { id: group }), 'cancelled');
  report('group cancellation and pending applications');
  const expiring = await a.run('create', { title: 'Short-lived listing' });
  const pending = await b.run('apply', { id: expiring, peer: a.uid });
  await a.run('expire', { id: expiring });
  await b.wait('read', { id: expiring }, 'expired');
  await a.wait('status', { id: pending }, 'not_selected');
  report('expiry and applicant status');
  const community = await a.run('community');
  await b.run('join', { id: community });
  const privateId = await a.run('create', {
    title: 'Members only pilot',
    community,
  });
  await b.wait('visible', { id: privateId });
  assert.equal(await b.run('read', { id: privateId }), 'open');
  await b.run('offline');
  await b.ctx.setOffline(true);
  await b.wait('online', {}, false);
  await b.wait('visible', { id: privateId }, false);
  await a.run('remove', { id: community, peer: b.uid });
  await b.ctx.setOffline(false);
  await b.run('connect');
  await b.wait('online');
  assert.equal(await b.run('read', { id: privateId }), null);
  assert.equal(await b.run('visible', { id: privateId }), false);
  report('offline, lost membership, reconnect and old link');
  assert.equal(await remote('block'), true);
  await b.wait('blocked', { peer: a.uid });
  assert.equal(await b.run('oldLink', { id }), false);
  assert.equal(await b.run('noticeTarget', { id: app, peer: a.uid }), 'none');
  await denied(a.run('meet', { id: app }));
  await denied(b.run('meet', { id: app }));
  report('second-tab block hides old listing and notice, both writes denied');
  assert.equal(await remote('unblock'), true);
  await b.wait('blocked', { peer: a.uid }, false);
  assert.equal(await b.run('oldLink', { id }), true);
  assert.equal(await b.run('noticeTarget', { id: app, peer: a.uid }), 'chat');
  await a.run('meet', { id: app });
  await second.close();
  assert.equal(await a.run('block', { peer: b.uid }), true);
  assert.equal(await a.run('noticeTarget', { id: app, peer: b.uid }), 'none');
  await denied(b.run('meet', { id: app }));
  assert.equal(await a.run('unblock', { peer: b.uid }), true);
  await b.run('meet', { id: app });
  report('unblock, reverse block and return to approved conversation');
  const nl = await open('nl', 375, 'dark');
  await capture(nl, 'dutch');
  assert.deepEqual(errors, []);
  report('four languages with no browser exceptions');
} finally {
  await browser?.close();
  server.close();
}
