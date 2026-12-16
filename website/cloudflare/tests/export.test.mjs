import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { build, project } from '../scripts/build.mjs';

const origin = 'https://glacierformac.com';
const pages = { '/': 'index.html', '/gallery': 'gallery.html', '/guide': 'guide.html' };
const repository = 'https://github.com/daniel-czar/glacier';
const recording = 'recording-20261102';

test('public export contains the three canonical pages, public assets and unchanged legacy recording', async () => {
  const temporary = await mkdtemp(path.join(tmpdir(), 'glacier-web-'));
  try {
    const report = await build(temporary);
    const names = report.publicFiles.map(file => file.path);
    const read = name => readFile(path.join(temporary, name), 'utf8');
    assert.deepEqual(names.filter(name => name.endsWith('.html')),
      ['404.html', ...Object.values(pages)].sort());
    assert.ok(!names.some(name => /(?:^|\/)(?:README|working-memory|backup|before|cyclone|receipts|reference|\.git)|assets\/real|\.md$/i.test(name)));
    for (const asset of ['assets/favicon.png', 'assets/apple-touch-icon.png',
      'assets/social-card.jpg', 'assets/InterVariable.ttf', 'assets/Inter-LICENSE.txt',
      'assets/providers/lobe-icons-LICENSE.txt', 'assets/providers/octicons-LICENSE.txt',
      'assets/providers/simple-icons-LICENSE.txt', 'assets/providers/sources.json']) {
      assert.ok(names.includes(asset), 'missing ' + asset);
    }

    const sitemap = await read('sitemap.xml');
    assert.deepEqual([...sitemap.matchAll(/<loc>([^<]+)<\/loc>/g)].map(([, url]) => url),
      Object.keys(pages).map(route => origin + route));
    const robots = await read('robots.txt');
    assert.ok(robots.includes('Allow: /\nSitemap: ' + origin + '/sitemap.xml'));

    const shareImages = new Set();
    for (const [route, name] of Object.entries(pages)) {
      const html = await read(name);
      assert.ok(!/\b(?:noindex|nofollow)\b/i.test(html), name);
      assert.ok(!/<script\b(?![^>]*\bsrc=)[^>]*>/i.test(html), name + ' has an inline script blocked by CSP');
      assert.ok(html.includes('rel="canonical" href="' + origin + route + '"'), name);
      assert.ok(html.includes('property="og:url" content="' + origin + route + '"'), name);
      for (const tag of ['property="og:image"', 'name="twitter:image"']) {
        const image = new RegExp(tag + ' content="([^"]+)"').exec(html)?.[1];
        assert.ok(image, name + ' missing ' + tag);
        const url = new URL(image);
        assert.equal(url.origin + url.pathname, origin + '/assets/social-card.jpg', name);
        shareImages.add(url.href);
      }
      assert.match(html, /class="gh-mark"/, name);
      assert.ok(html.includes('aria-label="Glacier on GitHub"'), name);
      assert.ok(html.includes('href="' + repository + '"'), name);
      const nav = html.match(/<nav aria-label="Main">([\s\S]*?)<\/nav>/)?.[1];
      assert.ok(nav, name + ' missing primary navigation');
      const tabs = [...nav.matchAll(/<a class="nav-page" href="([^"]+)"([^>]*)>/g)];
      assert.deepEqual(tabs.map(match => match[1]), Object.keys(pages));
      assert.deepEqual(tabs.filter(match => match[2].includes('aria-current="page"')).map(match => match[1]), [route]);
      assert.match(nav, /class="nav-grid"/);
      assert.match(nav, /class="nav-indicator"/);
      assert.ok(html.includes('href="/navigation.css"') && html.includes('src="/navigation.js"'));
    }
    const home = await read('index.html');
    assert.match(home, /href="\/gallery">Browse all 47 examples/);
    assert.match(home, /id="spotlights"/);
    assert.match(home, /href="#spotlights">See workflows/);
    assert.match(await read('quick-look.js'), /href="#spotlights">More workflows/);
    assert.equal(shareImages.size, 1, 'All social metadata must use the same share image version');
    const guide = await read('guide.html');
    assert.ok(guide.includes('href="' + repository + '/archive/refs/heads/main.zip"'));
    assert.match(guide, /Build Glacier from source/i);

    const notFound = await read('404.html');
    assert.match(notFound, /<meta name="robots" content="noindex">/);
    assert.match(notFound, /href="\/">Back to Glacier/);

    const legacy = ['omni-mail-express.mp4', 'omni-mail-express.webm',
      'omni-mail-express-poster.jpg', 'recording.css'];
    assert.deepEqual(names.filter(name => name.startsWith('media/')),
      legacy.map(name => 'media/' + recording + '/' + name).sort());
    for (const name of legacy) {
      const source = await readFile(path.resolve(project, '../shared', recording, name));
      const output = await readFile(path.join(temporary, 'media', recording, name));
      assert.deepEqual(output, source, name + ' bytes changed');
    }
  } finally { await rm(temporary, { recursive: true, force: true }); }
});

test('setup instructions match the README build and keep the prompt inspectable', async () => {
  const guide = await readFile(path.resolve(project, '../glacier/guide.html'), 'utf8');
  const readme = await readFile(path.resolve(project, '../../README.md'), 'utf8');
  const documented = /## Try it locally[\s\S]*?```sh\n([\s\S]*?)\n```/.exec(readme)[1].trim();
  const commands = /<pre [^>]*id="build-commands"[^>]*>([^<]+)<\/pre>/.exec(guide)[1].trim();
  assert.equal(commands.replaceAll(' &amp;&amp;\n', '\n'), documented);
  assert.equal(commands.split(' &amp;&amp;\n').length, 4, 'each step waits for the previous one to succeed');
  const prompt = /<div [^>]*id="agent-prompt"[^>]*>([^<]+)<\/div>/.exec(guide)[1];
  assert.ok(prompt.includes(repository));
  assert.ok(prompt.includes(documented.split('\n')[2]));
  assert.ok(prompt.includes('Before running any project code'));
  assert.ok(prompt.indexOf('Before running any project code') < prompt.indexOf('Build with uv run'));
  assert.match(guide, /aria-controls="prompt-panel"/);
  assert.match(guide, /data-copy="agent-prompt"/);
  assert.match(guide, /data-copy="build-commands"/);
  assert.match(guide, /src="\/build-guide.js"/);
  assert.match(guide, /href="\/build-guide.css"/);
});

test('exported pages, styles and scripts use existing public assets and clean routes', async () => {
  const temporary = await mkdtemp(path.join(tmpdir(), 'glacier-web-'));
  try {
    const report = await build(temporary);
    const names = new Set(report.publicFiles.map(file => file.path));
    const pageIds = new Map();
    const files = new Map();
    for (const name of names) {
      if (!/\.(html|css|js)$/.test(name)) continue;
      const content = await readFile(path.join(temporary, name), 'utf8');
      files.set(name, content);
      if (name.endsWith('.html')) {
        const ids = [...content.matchAll(/\bid="([^"]+)"/g)].map(([, id]) => id);
        assert.equal(new Set(ids).size, ids.length, name + ' has duplicate IDs');
        pageIds.set(name, new Set(ids));
      }
    }
    // The gallery opens this catalogue entry from its hash at runtime.
    pageIds.get('gallery.html').add('ratio');
    for (const [name, content] of files) {
      assert.doesNotMatch(content, /(?:index|gallery|guide)\.html\b/, name + ' uses an obsolete page path');
      const refs = name.endsWith('.js')
        ? [...content.matchAll(/\b(assets\/[\w/-]+\.[\w.-]+)\b/g)].map(([, ref]) => ref)
        : [...content.matchAll(/(?:src|href|poster)="([^"]+)"|url\(["']?([^)'"\s]+)["']?\)/g)]
          .map(([, attr, url]) => attr || url);
      const route = Object.keys(pages).find(key => pages[key] === name) || '/' + name;
      for (const ref of refs) {
        const url = new URL(ref, origin + route);
        if (url.origin !== origin) continue;
        const file = pages[url.pathname] || url.pathname.slice(1);
        assert.ok(names.has(file), name + ' references missing ' + ref);
        if (url.hash && pageIds.has(file)) {
          assert.ok(pageIds.get(file).has(url.hash.slice(1)), name + ' references missing ' + ref);
        }
      }
    }
  } finally { await rm(temporary, { recursive: true, force: true }); }
});
