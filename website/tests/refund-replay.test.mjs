import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const page = readFileSync(new URL('../dist/examples/refund-replay.html', import.meta.url), 'utf8');
const data = page.match(/<script id="data" type="application\/octet-stream">([^<]+)<\/script\s*>/i);
const run = JSON.parse(Buffer.from(data[1], 'base64').toString('utf8'));

test('the public replay opens in tutorial mode with the script allowed by its offline policy', () => {
  assert.ok(page.includes('<main data-start="tutorial">'));
  const tags = page.match(/<script\b[^>]*>/gi);
  assert.deepEqual(tags.map(tag => tag.toLowerCase()), [
    '<script id="data" type="application/octet-stream">',
    '<script>',
  ]);
  const script = page.match(/<script>([\s\S]*?)<\/script\s*>/i)[1];
  const digest = createHash('sha256').update(script).digest('base64');
  assert.ok(page.includes(`script-src 'sha256-${digest}'`));
});

test('the published lesson reproduces the one-letter miss twice and verifies the fix on separate inputs', () => {
  const control = run.cells[0];
  const edit = run.cells[run.reducedIndex];
  assert.equal(run.outcome, 'verified');
  assert.equal(run.reduction.initial, 32);
  assert.equal(run.reduction.steps.at(-1).remaining, 1);
  assert.equal(edit.input, 'R' + control.input);
  assert.equal(edit.expected, control.expected);
  assert.deepEqual(control.original.map(trial => trial.reply), ['$12.40', '$12.40']);
  assert.deepEqual(edit.original.map(trial => trial.reply), ['12.40', '12.40']);
  assert.equal(run.cells.length, 11);
  const holdouts = run.cells.filter(cell => cell.verification).map(cell => cell.input);
  assert.equal(holdouts.length, 2);
  assert.equal(new Set(holdouts).size, 2);
  assert.ok(run.cells.every(cell => cell.verification || !holdouts.includes(cell.input)));
  assert.ok(run.cells.some(cell => cell.verification && run.original[cell.id] === 'failed'));
  for (const cell of run.cells) {
    assert.equal(run.patched[cell.id], 'passed');
    assert.deepEqual(cell.patched.map(trial => trial.reply), [cell.expected, cell.expected]);
  }
});

test('all replay downloads match the standalone developer example', () => {
  const files = [
    ['Check.swift', run.mac.swift],
    ['Pair.json', run.repro],
    ['Tests/RefundTests/RefundRegressionTests.swift', run.swift],
  ];
  for (const [path, download] of files) {
    const file = new URL('../../examples/OneLetter/' + path, import.meta.url);
    assert.equal(readFileSync(file, 'utf8'), download + '\n', path);
  }
});
