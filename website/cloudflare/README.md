---
id: 63bad45576afcb8a
alias: glove stove best unhappy witness shallow
kind: readme
title: Glacier Cloudflare deployment
created: '2026-11-04'
updated: '2026-12-15'
summary: Local build, verification and release boundaries for the Glacier website on Cloudflare.
tags: [glacier, website, cloudflare]
---

# Glacier website deployment

The [live site](https://glacierformac.com/) has used Workers Static Assets on the
existing Cloudflare account since 6 November 2026. HTTP redirects to HTTPS. This
folder builds the three-page website for local review and deployment. The source
repository is public under GPL-3.0-only. A signed Mac app download is pending.

## Local source workflow

Run from this folder with Node.js and npm:

```sh
npm ci
npm run build
npm test
WRANGLER_SEND_METRICS=false npm run check:cloudflare
WRANGLER_SEND_METRICS=false npm run preview
```

The preview opens at `http://127.0.0.1:8280/`. While it runs, use a second terminal
to run `npm run check:http`. That verifies the clean routes and redirects, each
asset against the manifest, the branded 404 and exact video byte ranges. These
checks run locally without a Cloudflare login.

`npm run package` creates `artifacts/glacier-cloudflare-LOCAL-READY.zip`, its SHA-256
file and an unpacked deployment folder. The ZIP includes its own `dist/`, Worker,
pinned npm dependency lock, configuration, public-file manifest and this guide.
It contains no Git history, backups, private receipts or earlier studies.

## Using the prepared ZIP

Extract the ZIP, enter `glacier-cloudflare/`, run `npm ci`, then use
`npm run preview` or `npm run check:cloudflare`. The ZIP is already built;
the source-only build/test/package commands above intentionally are not included.
Use the source folder for subsequent website edits and regenerate the ZIP.

## Public files and video

`scripts/build.mjs` uses an explicit allowlist. It copies only the selected
Glacier HTML, CSS, JavaScript, images, locally hosted Inter and its license,
provider marks and notices, and the finished masked recording. The three
canonical routes are `/`, `/gallery` and `/guide`. Requests for the HTML filenames
and trailing-slash aliases redirect to the clean routes. The existing
`/media/recording-20261102/` URLs and file bytes are preserved. Wrangler serves
public assets from `dist/`. The Worker and configuration sit outside it. Unknown
paths return the branded 404 with `noindex`.

`worker.mjs` handles only the two video paths. Cloudflare's asset service does
not supply partial responses itself; the Worker implements single byte ranges,
HEAD, unsatisfiable ranges and If-Range while preserving conditional responses.
Multiple or malformed ranges receive the complete file. The small bounded video
files make this simpler than adding an R2 account/storage dependency.
All other requests use static asset serving.

## Regenerating the share image

Open `scripts/social-card.html` in a local browser at a 1200 × 630 viewport.
Wait for the local font and images to finish loading, then capture that exact
viewport as a high-quality JPEG at `website/glacier/assets/social-card.jpg`.
Update the `?v=` share-image version in the Open Graph and Twitter metadata of
all three pages, then rebuild and rerun the local checks. The card template
stays outside `dist/`.

## Availability and remaining release work

- The site links the public source repository. The guide links a source ZIP and
  directs readers to the build instructions in the repository README.
- Complete Apple signing/notarization and the real first-use checks before
  presenting an app download as ready.
- The site owner deploys from the authorized Cloudflare account
  with `npm run deploy` in this folder. The configuration serves the apex domain
  `glacierformac.com`.

The previous deployment passed live checks for HTTPS, HTTP redirection, every exported asset,
excluded-file 404s, MP4/WebM full bytes and range responses, browser playback,
interactive examples and a 390-pixel mobile layout. The build manifest is a
local build artifact, not a live deployment status record. Hosted source-check results are available in the repository’s
[GitHub Actions](https://github.com/daniel-czar/glacier/actions). They do not
sign or publish a Mac app.

Each page declares its canonical and Open Graph URLs on `https://glacierformac.com`.
All three canonical routes appear in the sitemap and use the same share image.
The public site has no analytics, forms, AI requests or website-side credentials.
Static response headers restrict scripts and media to this origin while permitting
the inline styling used by the demos.

## Why this arrangement

An allowlisted export prevents accidental publication of the experiment root.
Workers Static Assets follows Cloudflare's current new-project recommendation;
a small video-only Worker provides Safari-compatible ranges. Copying the whole
experiment directory, rewriting the site in a framework, and adding R2 solely
for these small videos were unnecessary.

References: [static assets](https://developers.cloudflare.com/workers/static-assets/),
[range limitation](https://developers.cloudflare.com/workers/static-assets/billing-and-limitations/#range-requests),
[selective Worker routing](https://developers.cloudflare.com/workers/static-assets/binding/#run_worker_first).
