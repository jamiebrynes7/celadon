import { execFileSync, spawn } from 'node:child_process';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { createInterface } from 'node:readline';

export const root = resolve(import.meta.dirname, '../..');

/** Starts the demo on a free port, for its API alone. Without a situation, it is in the first one. */
export async function startDemo(situation?: string) {
  const dir = mkdtempSync(join(tmpdir(), 'celadon-ios-')), demo = join(dir, 'demo'), web = join(dir, 'web');
  const clean = () => rmSync(dir, { recursive: true, force: true });
  try {
    // It wants a frontend, which nobody looks at here.
    mkdirSync(join(web, 'assets'), { recursive: true });
    writeFileSync(join(web, 'index.html'), '<!doctype html><title>Celadon</title>');
    execFileSync('go', ['build', '-o', demo, './cmd/demo'], { cwd: root, stdio: ['ignore', 'inherit', 'inherit'] });
    // It stops once its input ends, so also if this process is killed.
    const running = spawn(demo, ['-web', web, '-stop-with-input', '-need-pictures', ...(situation ? [situation] : [])], { stdio: ['pipe', 'pipe', 'inherit'] });
    const ended = new Promise<void>((done) => running.on('close', () => done()));
    const address = await new Promise<string>((done, fail) => {
      createInterface(running.stdout).on('line', (line) => {
        const found = line.match(/http:\/\/127\.0\.0\.1:\d+/);
        if (found) done(found[0]);
      });
      running.on('error', fail);
      running.on('exit', () => fail(new Error('the demo ended')));
    });
    return {
      address,
      async stop() {
        running.stdin.end();
        await ended;
        clean();
      },
    };
  } catch (error) {
    clean();
    throw error;
  }
}
