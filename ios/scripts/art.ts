// Saves the pack that `just demo` opens first, with its pictures, in ios/Art, which git ignores. The app is built with it.
import { execFileSync, spawn } from 'node:child_process';
import { copyFileSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { createInterface } from 'node:readline';

const root = resolve(import.meta.dirname, '../..'), out = join(root, 'ios/Art');
const dir = mkdtempSync(join(tmpdir(), 'celadon-art-')), demo = join(dir, 'demo'), web = join(dir, 'web');
try {
  // The demo wants a frontend, but this only asks its API.
  mkdirSync(join(web, 'assets'), { recursive: true });
  writeFileSync(join(web, 'index.html'), '<!doctype html><title>Celadon</title>');
  execFileSync('go', ['build', '-o', demo, './cmd/demo'], { cwd: root, stdio: 'inherit' });
  const running = spawn(demo, ['-web', web, '-stop-with-input', '-need-pictures'], { stdio: ['pipe', 'pipe', 'inherit'] });
  const ended = new Promise<void>((done) => running.on('close', () => done()));
  try {
    const address = await new Promise<string>((done, fail) => {
      createInterface(running.stdout).on('line', (line) => {
        const found = line.match(/http:\/\/127\.0\.0\.1:\d+/);
        if (found) done(found[0]);
      });
      running.on('exit', () => fail(new Error('the demo ended')));
    });
    const ask = async (path: string, init?: RequestInit) => {
      const answer = await fetch(address + path, init);
      if (!answer.ok) throw new Error(`${path} answered with ${answer.status}: ${await answer.text()}`);
      return answer;
    };
    const home = await (await ask('/api/home')).json();
    const pack = home.waiting.at(-1);
    const opened = await (await ask(`/api/packs/${pack.id}/opening`, { method: 'PUT' })).json();
    rmSync(out, { recursive: true, force: true });
    mkdirSync(out, { recursive: true });
    const save = async (url: string, name: string) => {
      writeFileSync(join(out, name), Buffer.from(await (await ask(url)).arrayBuffer()));
      return name;
    };
    const { wrapper, cardBack } = opened;
    const cards = await Promise.all(opened.cards.map(async ({ name, type, rarity, isNew, coins, image, mask }: any, i: number) => ({
      name, type, rarity, isNew, coins, image: await save(image, `card-${i}.webp`), ...(mask && { mask: await save(mask, `mask-${i}.webp`) }),
    })));
    const info = { tint: wrapper.tint, front: await save(wrapper.front, 'front.webp'), back: await save(wrapper.back, 'back.webp'), cardBack: await save(cardBack, 'card-back.webp'), cards };
    writeFileSync(join(out, 'pack.json'), JSON.stringify(info, null, 2));
    copyFileSync(join(root, 'web/src/assets/wrinkle.webp'), join(out, 'wrinkle.webp'));
    console.log(`${cards.length} cards are in ios/Art: ${cards.map((c) => c.name).join(', ')}`);
  } finally {
    running.stdin.end();
    await ended;
  }
} finally {
  rmSync(dir, { recursive: true, force: true });
}
