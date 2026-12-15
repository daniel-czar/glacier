import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFile, writeFile, mkdir } from 'node:fs/promises';
import path from 'node:path';
import { project } from './build.mjs';

const origin = new URL(process.argv[2] || 'http://127.0.0.1:8280');
assert.ok(['127.0.0.1', 'localhost', '[::1]'].includes(origin.hostname), 'This check only targets local preview');
const request = (pathname, options) => fetch(new URL(pathname, origin), { redirect: 'manual', ...options });
const checks = [];
const manifest = JSON.parse(await readFile(path.join(project, 'build-manifest.json'), 'utf8'));
const pageRoutes = { 'index.html': '/', 'gallery.html': '/gallery', 'guide.html': '/guide' };
const digest = data => createHash('sha256').update(data).digest('hex');
for (const { path: file, bytes, sha256 } of manifest.publicFiles) {
  if (file === '_headers' || file === '404.html') continue;
  const route = pageRoutes[file] || '/' + file;
  const response = await request(route);
  assert.equal(response.status, 200, route);
  const body = Buffer.from(await response.arrayBuffer());
  assert.equal(body.length, bytes, route);
  assert.equal(digest(body), sha256, route);
  if (file in pageRoutes) {
    assert.match(response.headers.get('content-type') || '', /^text\/html\b/, route);
    assert.match(response.headers.get('content-security-policy') || '', /script-src 'self'/, route);
    assert.equal(response.headers.get('x-content-type-options'), 'nosniff', route);
    assert.equal(response.headers.get('x-frame-options'), 'DENY', route);
    assert.equal(response.headers.get('referrer-policy'), 'strict-origin-when-cross-origin', route);
    assert.equal(response.headers.get('permissions-policy'), 'camera=(), microphone=(), geolocation=()', route);
    assert.doesNotMatch(response.headers.get('x-robots-tag') || '', /\b(?:noindex|nofollow)\b/i, route);
    assert.ok(body.includes('rel="canonical" href="https://' + manifest.domain + route + '"'), route);
  }
}
checks.push('All public assets match the export exactly, with clean routes and security headers');

for (const [file, route] of Object.entries(pageRoutes)) {
  const aliases = route === '/' ? ['/' + file] : ['/' + file, route + '/'];
  for (const alias of aliases) {
    const response = await request(alias);
    assert.equal(response.status, 307, alias);
    assert.equal(new URL(response.headers.get('location'), origin).href, new URL(route, origin).href, alias);
  }
}
const filteredGallery = await request('/gallery?connection=local');
assert.equal(filteredGallery.status, 200);
assert.equal(digest(Buffer.from(await filteredGallery.arrayBuffer())),
  manifest.publicFiles.find(file => file.path === 'gallery.html').sha256);
checks.push('HTML and trailing-slash aliases redirect, and the gallery route accepts filter parameters');

const notFound = manifest.publicFiles.find(file => file.path === '404.html');
for (const excluded of [
  '/_headers', '/backup.zip', '/README.md', '/worker.mjs', '/package.json', '/build-manifest.json',
  '/receipts/private.json', '/before/', '/cyclone/', '/.git/config', '/assets/real/omni-real.mp4',
  '/glacier-baseline.zip', '/compare', '/carousel.html', '/combined.html', '/explore', '/github/',
  '/mail-study', '/map.html', '/story.html', '/tip', '/missing/nested/path',
]) {
  const response = await request(excluded);
  assert.equal(response.status, 404, excluded);
  const body = Buffer.from(await response.arrayBuffer());
  assert.equal(digest(body), notFound.sha256, excluded);
  assert.match(body.toString(), /<meta name="robots" content="noindex">/, excluded);
}
checks.push('Excluded files, mock pages and unknown paths return the branded noindex 404');

for (const extension of ['mp4', 'webm']) {
  const file = `media/recording-20261102/omni-mail-express.${extension}`;
  const expected = await readFile(path.join(project, 'dist', file));
  const full = await request(`/${file}`);
  assert.equal(full.status, 200);
  assert.equal(full.headers.get('accept-ranges'), 'bytes');
  assert.deepEqual(Buffer.from(await full.arrayBuffer()), expected);
  for (const [header, start, end] of [
    ['bytes=0-1', 0, 1], ['bytes=128-255', 128, 255],
    ['bytes=-32', expected.length - 32, expected.length - 1],
    [`bytes=${expected.length - 16}-`, expected.length - 16, expected.length - 1],
  ]) {
    const response = await request(`/${file}`, { headers: { Range: header } });
    assert.equal(response.status, 206, header);
    assert.equal(response.headers.get('content-range'), `bytes ${start}-${end}/${expected.length}`);
    assert.equal(response.headers.get('content-length'), String(end - start + 1));
    assert.deepEqual(Buffer.from(await response.arrayBuffer()), expected.subarray(start, end + 1));
  }
  const invalid = await request(`/${file}`, { headers: { Range: `bytes=${expected.length}-` } });
  assert.equal(invalid.status, 416);
  assert.equal(invalid.headers.get('content-range'), `bytes */${expected.length}`);
  const head = await request(`/${file}`, { method: 'HEAD', headers: { Range: 'bytes=0-1' } });
  assert.equal(head.status, 200);
  assert.equal(head.headers.get('content-length'), String(expected.length));
  const mismatched = await request(`/${file}`, { headers: { Range: 'bytes=0-1', 'If-Range': '"old"' } });
  assert.equal(mismatched.status, 200);
  await mismatched.arrayBuffer();
  checks.push(`${extension}: full bytes, Safari probe, middle/suffix/open ranges, 416, HEAD and If-Range`);
}
await mkdir(path.join(project, 'artifacts'), { recursive: true });
await writeFile(path.join(project, 'artifacts/http-checks.json'), JSON.stringify({ origin: origin.origin, passed: true, checks }, null, 2) + '\n');
console.log(JSON.stringify({ passed: true, checks }, null, 2));
