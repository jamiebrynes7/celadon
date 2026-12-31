import { execFileSync, spawn } from 'node:child_process';
import { mkdirSync, mkdtempSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { availableParallelism, tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { createInterface } from 'node:readline';
import { Chrome, findChrome } from './chrome.ts';
import { isSafeFolder } from './folder.ts';
import { UsageError, fileNames, isPictureOf, parse, usage, type Order } from './order.ts';
import { Page } from './page.ts';
import type { Scene } from './scenes.ts';

const root = resolve(import.meta.dirname, '../..');

/** How many scenes play at once. More of them would slow down what moves. */
const AT_ONCE = Math.min(4, Math.ceil(availableParallelism() / 3));

/** What was started, to be stopped in the opposite order. */
const cleanups: (() => unknown)[] = [];
let cleaning: Promise<void> | undefined;
const cleanUp = () => cleaning ??= (async () => {
  for (const clean of cleanups.reverse()) {
    try {
      await clean();
    } catch (error) {
      console.error('cleaning up failed:', error);
      process.exitCode = 1;
    }
  }
})();
for (const [signal, code] of [['SIGINT', 130], ['SIGTERM', 143], ['SIGHUP', 129]] as const) process.on(signal, () => void cleanUp().then(() => process.exit(code)));

/** Builds the frontend and the demo as they are now, away from the checkout's own. */
function build() {
  const dir = mkdtempSync(join(tmpdir(), 'celadon-shots-build-')), web = join(dir, 'web'), demo = join(dir, 'demo');
  cleanups.push(() => rmSync(dir, { recursive: true, force: true }));
  const run = (command: string, ...args: string[]) => execFileSync(command, args, { cwd: root, stdio: ['ignore', 'ignore', 'inherit'] });
  run('just', 'web-deps');
  // Vite's lock keeps two builds out of one folder, and this one has its own.
  run('npm', '--prefix', 'web', 'run', 'build', '--', '--outDir', web, '--emptyOutDir', '--logLevel', 'warn', '--bypass-lock');
  run('go', 'build', '-o', demo, './cmd/demo');
  return { web, demo };
}

/** Starts a demo on a free port, and resolves to its address. */
function startDemo({ web, demo }: { web: string; demo: string }) {
  // It stops once its input ends, so also if this process is killed.
  const running = spawn(demo, ['-web', web, '-stop-with-input', '-need-pictures'], { stdio: ['pipe', 'pipe', 'inherit'] });
  const exited = new Promise<void>((done) => running.on('close', () => done()));
  cleanups.push(() => {
    running.stdin.end();
    return exited;
  });
  return new Promise<string>((done, fail) => {
    createInterface(running.stdout).on('line', (line) => {
      const address = line.match(/http:\/\/127\.0\.0\.1:\d+/);
      if (address) done(address[0]);
      else fail(new Error(`the demo gave no address, but said “${line}”`));
    });
    running.on('error', fail);
    running.on('exit', () => fail(new Error('the demo ended')));
  });
}

async function take(order: Order) {
  const { scenes, out, size, isFlat } = order;
  if (!isSafeFolder(out)) throw new UsageError(`git doesn't ignore ${out}. Pictures show copyrighted cards, so use a folder in .shots/ or outside any repository`);
  const path = findChrome();
  mkdirSync(out, { recursive: true });
  // Whatever fails from here on must not look like a success of an earlier run.
  for (const { name } of scenes) for (const file of readdirSync(out)) if (isPictureOf(name, order, file)) rmSync(join(out, file));

  const built = build(), chrome = new Chrome(path, { hasWebGL: !isFlat });
  cleanups.push(() => chrome.stop());
  const left = [...scenes];
  let failures = 0;
  const play = async (scene: Scene, address: string) => {
    const tab = await chrome.open();
    try {
      const page = await Page.open(tab, address, size, isFlat);
      await scene.play(page);
      page.check();
      if (!page.shots.length) throw new Error('it took no picture');
      const names = fileNames(scene.name, order, page.shots.map(({ step }) => step));
      for (const [i, { png }] of page.shots.entries()) {
        writeFileSync(join(out, names[i]), png);
        console.log(join(out, names[i]));
      }
    } catch (error) {
      if (cleaning) return;
      failures++;
      console.error(`${scene.name} failed: ${(error as Error).message}`);
    }
    // One that is stuck goes along with Chrome.
    await tab.close().catch(() => {});
  };
  // Alone, as it may have to download the cards' pictures, or fail to.
  const first = await startDemo(built);
  // Each with a demo of its own, as that has one situation at a time.
  await Promise.all(Array.from({ length: Math.min(AT_ONCE, scenes.length) }, async (_, i) => {
    const address = i === 0 ? first : await startDemo(built);
    for (let scene = left.shift(); scene; scene = left.shift()) await play(scene, address);
  }));
  if (failures) throw new Error(`${failures} of ${scenes.length} scenes failed`);
}

try {
  const order = parse(process.argv.slice(2), root);
  if (order) await take(order);
  else console.log(usage());
} catch (error) {
  if (!cleaning) {
    console.error(error instanceof UsageError ? `${error.message}\n\n${usage()}` : `error: ${(error as Error).message}`);
    process.exitCode = 1;
  }
}
await cleanUp();
