import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const root = new URL('../../', import.meta.url);
const destination = new URL('../dist/examples/refund-replay.html', import.meta.url);
// Always render the synthetic bundled example. Never accept a developer's exported replay as input.
const replay = execFileSync('swift', ['run', '--jobs', '2', 'intents-bench', 'example', '--html'], {
  cwd: fileURLToPath(root), encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'],
}).trimEnd() + '\n';
const route = 'https://intents-workbench.coryparry.chatgpt.site/examples/refund-replay';
const title = '<title>Intents · Input debugger</title>';
const footer = '</footer>';
if (!replay.includes(title) || !replay.includes(footer) || !replay.includes('<main>') || !replay.includes('id="guideNext"')) {
  throw Error('Review the updated replay template.');
}
const data = replay.match(/<script id="data" type="application\/octet-stream">([^<]+)<\/script>/);
if (!data) throw Error('Missing recorded example.');
const run = JSON.parse(Buffer.from(data[1], 'base64').toString('utf8'));
if (run.outcome !== 'verified' || run.usesAppCode || run.check !== 'exact' || run.prompt !== '{{input}}' ||
    run.reducedIndex == null || !run.instruction || !run.instructions ||
    run.cells[run.reducedIndex].input !== 'R' + run.cells[0].input || run.original[0] !== 'passed' ||
    run.original[run.reducedIndex] !== 'failed' || !run.cells.some(c => c.verification && run.original[c.id] === 'failed')) {
  throw Error('The bundled recording no longer matches the guided example.');
}
const page = replay
  .replace('<main>', '<main data-start="tutorial">')
  .replace(title, `<title>One letter made the dollar sign disappear · Intents</title>
<meta name="description" content="Replay a real Apple Foundation Models failure on synthetic email. Inspect the edit and repair, then download a Swift check for your own Mac.">
<link rel="canonical" href="${route}">
<link rel="alternate" type="text/markdown" href="${route}.html.md">`)
  .replace(footer, `<p style="margin-top:12px">The debugger requires a development build. The Intents 1.8.0 installer predates this example.</p>
<p><a style="color:var(--accent)" href="https://coryparry.dev/projects/intents">About Intents</a> · <a style="color:var(--accent)" href="https://github.com/coryparrry/Intents">Get the source on GitHub</a></p></footer>`);
if (process.argv.includes('--check')) {
  const index = readFileSync(new URL('../dist/index.html', import.meta.url), 'utf8');
  const source = index.match(/href="([^"]+)">Replay the one-letter bug</)?.[1];
  if (!source || new URL(source.replace(/^\//, ''), new URL('../dist/', import.meta.url)).href !== destination.href) {
    throw Error('The homepage must link directly to the replay file for static previews.');
  }
  if (readFileSync(destination, 'utf8') !== page) throw Error('Run node scripts/refund-replay.mjs to refresh the example.');
} else {
  writeFileSync(destination, page);
}
