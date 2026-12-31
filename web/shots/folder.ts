import { spawnSync } from 'node:child_process';
import { existsSync } from 'node:fs';
import { dirname, join } from 'node:path';

/** Whether git can't pick up a picture there, because it ignores the folder or has no repository around it. Any doubt counts as no. */
export function isSafeFolder(out: string) {
  let there = out;
  while (!existsSync(there)) there = dirname(there);
  const { status, stderr } = spawnSync('git', ['-C', there, 'check-ignore', '-q', join(out, 'picture.png')], { encoding: 'utf8', env: { ...process.env, LC_ALL: 'C' } });
  return status === 0 || status === 128 && stderr.includes('not a git repository');
}
