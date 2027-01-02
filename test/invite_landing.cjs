// Run with node test/invite_landing.cjs. No browser, Firebase or network needed.
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const script = fs.readFileSync('web/landing.html', 'utf8').match(/<script>([\s\S]*?)<\/script>/)[1];

function openLanding(query) {
  const elements = new Map();
  function element(id) {
    if (!elements.has(id)) elements.set(id, {
      style: {}, setAttribute() {}, appendChild() {}, addEventListener() {}
    });
    return elements.get(id);
  }
  const document = {
    documentElement: {}, getElementById: element, querySelector: element,
    querySelectorAll: () => Array.from({length: 10}, () => ({})),
    createElement: element
  };
  const navigator = {language: 'en'};
  const window = {navigator, matchMedia: () => ({matches: false}), addEventListener() {}};
  vm.runInNewContext(script, {URLSearchParams, location:{search:query}, navigator, window, document});
  return {element, params:new URL(element('openApp').href,'https://elver-codex.web.app').searchParams};
}

for (const lang of ['en','tr','nl','de']) {
  const strings = JSON.parse(fs.readFileSync('lib/l10n/app_' + lang + '.arb','utf8'));
  for (const visit of ['week','eindhoven']) {
    const {element, params} = openLanding('?visit='+visit+'&ref=invite_'+visit+'&lang='+lang);
    assert.equal(params.get('lang'),lang);
    assert.equal(params.get('visit'),visit);
    assert.equal(params.get('ref'),'invite_'+visit);
    assert.equal(element('pitch').textContent,visit==='week'?strings.inviteWeekText:strings.inviteArrivalText);
    assert.equal(element('.qr').hidden,true);
    for (const id of ['privacyLink', 'safetyLink']) {
      assert.equal(element(id).hash, lang === 'tr' ? 'tr' : 'en');
      assert.ok(element(id).textContent);
      if (lang === 'de' || lang === 'nl') assert.match(element(id).textContent, /\(EN\)/);
    }
  }
}
assert.equal(openLanding('?lang=constructor').params.get('lang'),'en');
assert.equal(openLanding('?lang=tr&code=secret').params.has('code'),false);
const group = openLanding('?community=abc&code=A%2BB&lang=de&ref=pilot').params;
assert.deepEqual(Object.fromEntries(group),{ref:'pilot', community:'abc', code:'A+B', lang:'de'});
assert.equal(openLanding('?visit=week&listing=123').params.get('visit'),null);
assert.equal(openLanding('?visit=other').params.get('visit'),null);
const community = openLanding('?community=abc&code=123&visit=eindhoven').params;
assert.equal(community.get('visit'),null);
assert.equal(community.get('code'),'123');
for (const name of ['privacy', 'child-safety']) {
  const html = fs.readFileSync('web/' + name + '.html', 'utf8');
  const other = name === 'privacy' ? 'child-safety' : 'privacy';
  for (const lang of ['en','tr']) {
    assert.ok(html.includes('<article lang="' + lang + '" id="' + lang + '">'));
    assert.ok(html.includes('href="/' + other + '.html#' + lang + '"'));
    const headings = [...html.matchAll(new RegExp('<h2[^>]*id="(' + lang + '-[0-9]+)">([^<]+)</h2>', 'g'))];
    assert.ok(headings.length > 0);
    for (const [,id,title] of headings) {
      assert.ok(html.includes('href="#' + id + '">' + title + '</a>'));
    }
  }
}
console.log('Landing copy, routing and policy navigation passed for four languages.');
