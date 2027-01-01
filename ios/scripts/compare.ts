// Draws ios/compare/stills.json with the web game's modules in headless Chrome and with the Metal renderer, and compares the
// two pixel by pixel, or only the stills that are named. The sheets in .shots/compare have the web, Metal and their difference, eight times as strong.
import { execFileSync } from 'node:child_process';
import { mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { join } from 'node:path';
import { Chrome, findChrome } from '../../web/shots/chrome.ts';
import { root, startDemo } from './demo.ts';

const out = join(root, '.shots/compare');
const { createServer } = await import(createRequire(join(root, 'web/package.json')).resolve('vite'));
const names = process.argv.slice(2), file = join(out, 'stills.json');
const stills = JSON.parse(readFileSync(join(root, 'ios/compare/stills.json'), 'utf8')).filter(({ name }: { name: string }) => !names.length || names.includes(name));
if (!stills.length) throw new Error(`there is no still called ${names.join(' or ')}`);
const pack = join(out, 'pack'), web = join(out, 'web'), metal = join(out, 'metal');
rmSync(out, { recursive: true, force: true });
for (const dir of [pack, web, metal]) mkdirSync(dir, { recursive: true });
writeFileSync(file, JSON.stringify(stills));

/** Hands what the demo answers in a situation to save, with a way to keep a picture of it under a name. */
async function fromDemo(situation: string | undefined, save: (ask: (path: string, init?: RequestInit) => Promise<any>, keep: (path: string, name: string) => Promise<string>) => Promise<void>) {
  const demo = await startDemo(situation);
  try {
    const ask = async (path: string, init?: RequestInit) => {
      const answer = await fetch(demo.address + path, init);
      if (!answer.ok) throw new Error(`${path} answered with ${answer.status}`);
      return answer;
    };
    await save(async (path, init) => (await ask(path, init)).json(), async (path, name) => {
      writeFileSync(join(pack, name), Buffer.from(await (await ask(path)).arrayBuffer()));
      return name;
    });
  } finally {
    await demo.stop();
  }
}

/** The pack that the demo opens first, with its pictures. */
const savePack = () => fromDemo(undefined, async (ask, keep) => {
  const { waiting } = await ask('/api/home');
  const { wrapper, cardBack, cards } = await ask(`/api/packs/${waiting.at(-1).id}/opening`, { method: 'PUT' });
  writeFileSync(join(pack, 'pack.json'), JSON.stringify({
    front: await keep(wrapper.front, 'front.webp'), back: await keep(wrapper.back, 'back.webp'), cardBack: await keep(cardBack, 'card-back.webp'),
    cards: await Promise.all(cards.map(async ({ image, mask }: { image: string; mask?: string }, i: number) => ({ image: await keep(image, `card-${i}.webp`), ...(mask && { mask: await keep(mask, `mask-${i}.webp`) }) }))),
  }));
});

/** The shelf and a binder, with the pictures of its first cards. */
const saveShelf = () => fromDemo('binders', async (ask, keep) => {
  const own = async (from: any): Promise<any> => {
    if (Array.isArray(from)) return Promise.all(from.map(own));
    if (typeof from === 'string' && /^\/(images|masks)\//.test(from)) return keep(from, from.replaceAll('/', '-').slice(1));
    return from && typeof from === 'object' ? Object.fromEntries(await Promise.all(Object.entries(from).map(async ([name, value]) => [name, await own(value)]))) : from;
  };
  const binder = await ask('/api/collection/base2');
  binder.pockets.splice(36);
  writeFileSync(join(pack, 'shelf.json'), JSON.stringify(await own({ collection: await ask('/api/collection'), binders: { base2: binder } })));
});

await Promise.all([savePack(), saveShelf()]);

const server = await createServer({ root: join(root, 'web'), configFile: false, logLevel: 'warn', server: { host: '127.0.0.1', port: 0, fs: { allow: [root] } } });
await server.listen();
const chrome = new Chrome(findChrome(), { hasWebGL: true });
try {
  const tab = await chrome.open();
  await tab.send('Emulation.setDeviceMetricsOverride', { width: 402, height: 812, deviceScaleFactor: 2, mobile: false });
  const { port } = server.httpServer.address();
  await tab.send('Page.navigate', { url: `http://127.0.0.1:${port}/compare/index.html?art=${encodeURIComponent(`/@fs${pack}`)}` });
  const ask = async (expression: string) => {
    const { result, exceptionDetails } = await tab.send('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true });
    if (exceptionDetails) throw new Error(exceptionDetails.exception?.description ?? exceptionDetails.text);
    return result.value;
  };
  for (const end = Date.now() + 20_000; await ask('document.body?.dataset.ready') !== 'yes';) {
    if (Date.now() > end) throw new Error('the page with the web game’s modules didn’t start');
    await new Promise((done) => setTimeout(done, 100));
  }
  for (const still of stills) writeFileSync(join(web, `${still.name}.png`), Buffer.from((await ask(`draw(${JSON.stringify(still)})`)).split(',')[1], 'base64'));
} finally {
  await chrome.stop();
  await server.close();
}
const env = { ...process.env, DEVELOPER_DIR: undefined, SDKROOT: undefined };
const compare = (...args: string[]) => execFileSync('/usr/bin/swift', ['run', '--quiet', '--package-path', 'ios/Kit', 'Compare', ...args], { cwd: root, env, stdio: ['ignore', 'pipe', 'inherit'] }).toString();
compare('stills', pack, file, metal);
console.log(compare('sheets', web, metal, join(out, 'sheets')));
