import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { isSafeFolder } from './folder.ts';

const hasGit = spawnSync('git', ['--version']).status === 0;

test('pictures only go where git doesn’t see them', { skip: !hasGit && 'there is no git' }, () => {
  const dir = mkdtempSync(join(tmpdir(), 'celadon-folder-'));
  try {
    assert.ok(isSafeFolder(join(dir, 'new/folder')), 'outside any repository');
    spawnSync('git', ['init', '-q', dir]);
    writeFileSync(join(dir, '.gitignore'), '/.shots/\n');
    assert.ok(isSafeFolder(join(dir, '.shots/before')), 'ignored');
    assert.ok(!isSafeFolder(join(dir, 'shots')), 'not ignored, in whichever repository');
  } finally {
    rmSync(dir, { recursive: true });
  }
});
