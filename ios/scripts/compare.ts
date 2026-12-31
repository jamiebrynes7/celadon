// Draws ios/compare/stills.json with the web game's modules in headless Chrome and with the Metal renderer, and compares the
// two pixel by pixel. The sheets in .shots/compare have the web, Metal and their difference, eight times as strong.
import { execFileSync } from 'node:child_process';
import { mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { join, resolve } from 'node:path';
import { Chrome, findChrome } from '../../web/shots/chrome.ts';

const root = resolve(import.meta.dirname, '../..'), out = join(root, '.shots/compare');
const { createServer } = await import(createRequire(join(root, 'web/package.json')).resolve('vite'));
const stills = JSON.parse(readFileSync(join(root, 'ios/compare/stills.json'), 'utf8'));
const web = join(out, 'web'), metal = join(out, 'metal');
rmSync(out, { recursive: true, force: true });
for (const dir of [web, metal]) mkdirSync(dir, { recursive: true });

const server = await createServer({ root: join(root, 'web'), configFile: false, logLevel: 'warn', server: { host: '127.0.0.1', port: 0, fs: { allow: [root] } } });
await server.listen();
const chrome = new Chrome(findChrome(), { hasWebGL: true });
try {
  const tab = await chrome.open();
  await tab.send('Emulation.setDeviceMetricsOverride', { width: 402, height: 812, deviceScaleFactor: 2, mobile: false });
  const { port } = server.httpServer.address();
  await tab.send('Page.navigate', { url: `http://127.0.0.1:${port}/probe/index.html?art=${encodeURIComponent(`/@fs${join(root, 'ios/Art')}`)}` });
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
const pictures = (...args: string[]) => execFileSync(join(root, 'ios/scripts/pictures.sh'), args, { cwd: root, stdio: ['ignore', 'pipe', 'inherit'] }).toString();
pictures('stills', 'ios/Art', 'ios/Game/Shaders.metal', metal, 'ios/compare/stills.json');
console.log(pictures('compare', web, metal, join(out, 'sheets')));
