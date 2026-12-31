# Intents showcase

A static, responsive Intents showcase with historical browser examples and a
practical getting-started guide. The report and workflow trace use recorded evaluation
outputs. The Mac App Intent example shows the JSON contract for a direct action check
in Intents 1.8.0.

All commands below run from the `website/` directory. From the repository root, enter it first:

```sh
cd website
```

## Local preview

```sh
python3 -m http.server 4173 --bind 127.0.0.1 --directory dist
```

Open `http://127.0.0.1:4173/`. No package installation is required. After changing
`dist/styles.css` or `dist/native.css`, run `node scripts/inline-styles.mjs` to
refresh the exact CSS embedded in the homepage. Keeping it inline removes two
render-blocking requests while preserving the authored cascade and first paint.

## Rebuild the one-letter example

The public example uses a bundled recording with synthetic inputs. On a Mac with the project’s Swift toolchain, regenerate it after changing the replay template, capture or Swift exports.

```sh
node scripts/refund-replay.mjs
node scripts/refund-replay.mjs --check
```

The script runs `intents-bench example --html` and adds the public page links. It never runs inference. Keep `dist/examples/refund-replay.html.md` in sync with the example. Private debugger exports belong outside the website.

## Checks

```sh
node --check dist/app.js
node --check dist/demo-data.mjs
node --check dist/demo-interactions.mjs
node scripts/inline-styles.mjs --check
node --test tests/*.test.mjs
```

`dist/` is the entire published artifact. `.openai/hosting.json` identifies the
Sites project. It contains no runtime secrets. The bundled Sites workflow owns
source synchronization and publication.

## Content and visual provenance

- Native app: current Intents development build and `WorkspaceStyle.swift`,
  inspected on 2 October 2026. Neutral canvas `#f5f5f7`, white panels, 12px panel
  corners, 8px control corners, 28px page padding, macOS system fonts and blue.
- Report: saved **Conversation behaviour** evaluation from 17 September 2026,
  17:34. All three prompts, reference answers, model outputs and judge explanations
  were transcribed from the actual app, including imperfect model responses.
- Trace: the same saved run, **Latest preference wins**, 13 measured spans.
  Expanded-scale bar placement follows the native view. Some inspector end
  times are rounded from the recorded start plus duration; displayed timings
  are not intended as performance benchmarks.
- Mac App Intent example: authored JSON inputs and expected returned value for
  the native Mac action test. Runtime evidence comes from the documented sample
  and environment.
- Reference direction: [Inspora](https://www.inspora.design/?category=Web), including
  its glassmorphism animation example: restrained depth, controlled transitions,
  clear typographic hierarchy. No third-party artwork was copied.
- Desktop previews retain the native interface geometry. On small screens the
  sidebar is hidden and tables scroll horizontally to preserve readable controls.
  Browser rendering approximates native materials; no screenshot is passed off
  as an interactive code render.

## Dependencies and licences

- GSAP **3.15.0**, from the official npm package. Local `gsap.min.js` and
  `ScrollTrigger.min.js`; package licence: https://gsap.com/standard-license.
  Copyright notices are preserved in both files. No runtime CDN dependency.
- Lucide Static **1.16.0**, the same version used by the native app. Symbols are
  extracted from its original SVGs. ISC licence in `dist/vendor/LUCIDE-LICENSE.txt`.
- Intents icon and app example: the Intents repository, MIT licence.
- System fonts only. PostHog EU provides anonymous, cookieless website analytics. No session recordings, form capture, or remote model calls.

Motion follows the operating system's reduced-motion preference. The page also
has a pause control with an optional local preference. App selection, filtering,
and search remain available when motion is paused.

## Search and AI discovery

The homepage contains its marketing content in static HTML, with canonical and
social metadata and Schema.org JSON-LD for the website, app, creator, and source
repository. No JavaScript is needed to read the product information.

The icon has responsive PNG sizes generated from the original app asset, plus a
96px favicon. The original 256px icon remains the social/structured-data image.
The below-fold icon loads lazily. Module preloads fetch the demo modules with
the app script. ResizeObserver supplies preview geometry without an immediate
layout read.

- `dist/robots.txt` permits crawlers and advertises the sitemap.
- `dist/sitemap.xml` lists the homepage, getting-started guide, privacy page, comparison hub, six comparisons, and five practical guides. Update `lastmod` when
  its substantive content changes, not on every deployment.
- `dist/llms.txt` is a concise reading guide following the optional llms.txt
  proposal. It is not an indexing requirement or a ranking guarantee.
- `dist/index.html.md` is a linked Markdown product overview. Keep its facts
  and the JSON-LD consistent with the visible site and current product.
- `dist/getting-started.html` and its Markdown alternate cover the Intents 1.8.0
  download, a first evaluation, document suites, instruction comparisons, and
  Mac App Intent tests.
- Sites serves that HTML at `/getting-started` and redirects its `.html` URL.
  Canonical, sitemap and internal links use the extensionless public route.
  A plain local static server may still require `/getting-started.html`.
- The 1.8.0 GitHub installer checksum matched the Homebrew cask on 28 December 2026.
  Recheck published release assets before updating version copy.
- `.openai/hosting.json` disables the homepage fallback for nonexistent URLs,
  so missing pages return HTTP 404 instead of duplicate homepage content.
- Alternate and canonical links are in the HTML head. Sites serves the text
  files with their appropriate content types; its static deployment does not
  apply Cloudflare `_headers` files.

For anonymous production delivery checks after publication:

```sh
node scripts/check-discovery.mjs
```

For local delivery verification, start the static server above and run
`node scripts/check-discovery.mjs --base http://127.0.0.1:4173/` in another terminal.
The canonical and sitemap URLs must still refer to the public Site.

Public Sites access is required. The checks use representative crawler
user-agent headers; they do not prove visits from real crawler IPs, indexing,
rankings, or inclusion in AI answers. Search Console / Bing Webmaster ownership
verification and sitemap submission can be completed by the domain owner.
IndexNow uses the separate generated ownership file described below; it does
not establish Search Console or Bing Webmaster account ownership.

References: [Google AI search guidance](https://developers.google.com/search/docs/appearance/ai-features),
[OpenAI crawlers](https://developers.openai.com/api/docs/bots),
[Anthropic crawlers](https://support.claude.com/en/articles/8896518-does-anthropic-crawl-data-from-the-web-and-how-can-site-owners-block-the-crawler),
[llms.txt proposal](https://llmstxt.org/), and [Schema.org SoftwareApplication](https://schema.org/SoftwareApplication).

## IndexNow after publication

The root `dist/indexnow-key.txt` is the generated IndexNow ownership proof.
Keep it stable across deployments and out of the sitemap. It must be publicly
served before submitting URLs. The submission script uses its explicit root
`keyLocation`, so it covers this Site's host without DNS or a custom domain.

Preview the sitemap URLs without sending any network request:

```sh
node scripts/submit-indexnow.mjs
```

After a successful Sites deployment, verify production delivery, then submit
only the pages that were just added, materially changed, or deleted. Use
extensionless canonical paths; deleted pages do not need to remain in the
sitemap. For example, after publishing changes to these two pages:

```sh
node scripts/check-discovery.mjs
node scripts/submit-indexnow.mjs --submit /compare /guides/intents-mcp-coding-agents
```

`--submit` requires explicit paths or same-origin HTTPS URLs. The script
deduplicates them, enforces the 10,000-URL batch limit, verifies the live key
matches this checkout, and sends one JSON POST to `https://api.indexnow.org/indexnow`.
It refuses redirects or a missing/mismatched key. It does not run from visitors'
browsers or on a schedule, and ordinary discovery checks never send notifications.

HTTP 200 means the URLs were received; HTTP 202 means key validation is still
pending. Neither proves crawling, indexing, or ranking. Errors exit nonzero;
there are no automatic retries. Investigate 403/422 responses and wait after
429 rate limits instead of repeatedly resubmitting. Participating search engines
share notifications, so there is no need to post the same batch to each one.

References: [IndexNow protocol](https://www.indexnow.org/documentation) and
[submission guidance](https://www.indexnow.org/faq). This is a publishing step,
not an indexing guarantee or a Google Search Console submission.

## Website analytics

PostHog EU project 266962 measures anonymous, cookieless traffic. All product, comparison, guide, and privacy pages load `analytics.mjs` asynchronously. Preview/localhost domains do not initialize PostHog. Production events have `site: intents`, `analytics_source: website`, and `is_test: false`.

- `$pageview` / `$pageleave`: visits, daily anonymous visitors, pages, referrals, campaign sources and session duration.
- `website_download_clicked`: `download_location` (navigation, hero, closing, getting_started, comparison, guide), `download_type` (release_page or disk_image), `release_version`, `platform`, `download_url`. It measures clicks, not completed downloads or installs.
- `?analytics_test=1` marks a manual verification visit and its clicks as `is_test: true`; the dedicated dashboard excludes these.

Cookieless server hash mode is enabled in PostHog. IP-derived country enrichment and reliable returning-user counts across days are unavailable in this mode. No session replay, text/form autocapture, heatmaps or exception capture is enabled by this integration. Only UTM campaign parameters survive URL sanitization. Browser privacy signals prevent SDK loading. The privacy page can store an opt-out preference, propagated to other open tabs.

## Editorial pages

Comparison and practical guide routes use extensionless canonicals and matching `.html.md` alternates. Keep both formats in sync. Update the sitemap, llms.txt, homepage links, and checked dates when substantive facts change. Competitor statements link to official sources; “check” means unverified, not unsupported. `tests/guides.test.mjs` covers route resolution, metadata, release links, FAQ parity, and Markdown coverage.
