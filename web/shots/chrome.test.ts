import assert from 'node:assert/strict';
import { chmodSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test, { after } from 'node:test';
import { Chrome, findChrome } from './chrome.ts';

const dir = mkdtempSync(join(tmpdir(), 'celadon-chrome-'));
after(() => rmSync(dir, { recursive: true }));

/** Something that can be run in place of Chrome. */
function program(name: string, code: string) {
  const path = join(dir, name);
  writeFileSync(path, `#!${process.execPath}\n${code}`);
  chmodSync(path, 0o755);
  return path;
}

test('Chrome is found on the PATH, and CHROME_PATH comes first', () => {
  mkdirSync(join(dir, 'bin'));
  const chromium = program('bin/chromium', ''), other = program('other', '');
  const PATH = `/nowhere:${join(dir, 'bin')}`;
  assert.equal(findChrome({ PATH }, 'linux'), chromium);
  assert.equal(findChrome({ PATH, CHROME_PATH: other }, 'linux'), other);
  assert.throws(() => findChrome({ PATH, CHROME_PATH: '/nowhere/chrome' }, 'linux'), /CHROME_PATH/);
  assert.throws(() => findChrome({ PATH: '/nowhere' }, 'linux'), /CHROME_PATH/);
});

test('a Chrome that ends says why', async () => {
  const chrome = new Chrome(program('broken', 'console.error("no sandbox"); process.exit(7)'), { hasWebGL: false });
  await assert.rejects(chrome.open(), /code 7.*no sandbox/s);
  await chrome.stop();
});

test('a Chrome that doesn’t answer isn’t waited for', async () => {
  const chrome = new Chrome(program('silent', 'setInterval(() => {}, 1000)'), { hasWebGL: false, patience: 50 });
  await assert.rejects(chrome.open(), /didn’t answer/);
  await chrome.stop();
});
