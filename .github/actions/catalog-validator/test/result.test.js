'use strict';

const assert = require('node:assert/strict');
const {spawnSync} = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const {MAX_CATALOG_BYTES} = require('../src/catalog');

const sha = 'a'.repeat(40);
const actionPath = path.resolve(__dirname, '../dist/index.js');
const inlineCatalog = {type: 'file', sha, encoding: 'base64'};

const cases = [
  {
    name: 'declared bytes above the limit',
    item: {...inlineCatalog, size: MAX_CATALOG_BYTES + 1, encoding: 'none'},
    outcome: 'invalid',
    code: 'catalogTooLarge',
  },
  {
    name: 'decoded bytes above the limit',
    item: {...inlineCatalog, size: MAX_CATALOG_BYTES, content: boundaryContent(MAX_CATALOG_BYTES + 1)},
    outcome: 'invalid',
    code: 'catalogTooLarge',
  },
  {
    name: 'exactly the byte limit',
    item: {...inlineCatalog, size: MAX_CATALOG_BYTES, content: boundaryContent(MAX_CATALOG_BYTES)},
    outcome: 'valid',
  },
  {
    name: 'API failure',
    status: 503,
    outcome: 'operational_error',
    code: 'operationalError',
    message: /Contents API returned 503/,
  },
  {
    name: 'inline content unavailable',
    item: {...inlineCatalog, size: 2, encoding: 'none'},
    outcome: 'operational_error',
    code: 'operationalError',
    message: /did not return inline base64/,
  },
];

function boundaryContent(bytes) {
  return Buffer.from('{}' + ' '.repeat(bytes - 2)).toString('base64');
}

function runWithMockedFetch() {
  const {status, item} = JSON.parse(require('node:fs').readFileSync(process.argv[1], 'utf8'));
  globalThis.fetch = async (url) => {
    if (url.includes('/git/commits/')) return {ok: true, status: 200};
    if (status) return {ok: false, status, statusText: 'Unavailable'};
    return {ok: true, status: 200, json: async () => item};
  };
  require(process.argv[2]);
}

for (const scenario of cases) {
  test(`bundled result-json for ${scenario.name}`, (t) => {
    const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'catalog-result-'));
    t.after(() => fs.rmSync(directory, {recursive: true, force: true}));
    const eventPath = path.join(directory, 'event.json');
    const outputPath = path.join(directory, 'output');
    const summaryPath = path.join(directory, 'summary');
    const scenarioPath = path.join(directory, 'scenario.json');
    fs.writeFileSync(eventPath, JSON.stringify({repository: {id: 1, full_name: 'owner/example'}}));
    fs.writeFileSync(outputPath, '');
    fs.writeFileSync(summaryPath, '');
    fs.writeFileSync(scenarioPath, JSON.stringify(scenario));

    const logPath = path.join(directory, 'action.log');
    const log = fs.openSync(logPath, 'w');
    const action = spawnSync(process.execPath, [
      '-e', `(${runWithMockedFetch.toString()})()`, scenarioPath, actionPath,
    ], {
      stdio: ['ignore', log, log],
      env: {
        ...(process.env.SystemRoot && {SystemRoot: process.env.SystemRoot}),
        'INPUT_GITHUB-TOKEN': 'offline-test-token',
        'INPUT_WORKFLOW-REPOSITORY': 'nathanmcnulty/azd-reference',
        'INPUT_WORKFLOW-FILE-PATH': '.github/workflows/catalog-metadata.yml',
        'INPUT_WORKFLOW-SHA': sha,
        GITHUB_EVENT_PATH: eventPath,
        GITHUB_EVENT_NAME: 'push',
        GITHUB_SHA: sha,
        GITHUB_OUTPUT: outputPath,
        GITHUB_STEP_SUMMARY: summaryPath,
      },
    });
    fs.closeSync(log);
    assert.ifError(action.error);
    assert.equal(action.status, scenario.outcome === 'valid' ? 0 : 1, fs.readFileSync(logPath, 'utf8'));
    const [header, json] = fs.readFileSync(outputPath, 'utf8').split(/\r?\n/);
    assert.match(header, /^result-json<</);
    const result = JSON.parse(json);
    assert.equal(result.outcome, scenario.outcome);
    assert.equal(result.catalogBlobSha, scenario.outcome === 'operational_error' ? null : sha);
    assert.deepEqual(result.errors.map(({code}) => code), scenario.code ? [scenario.code] : []);
    if (scenario.message) assert.match(result.errors[0].message, scenario.message);
  });
}
