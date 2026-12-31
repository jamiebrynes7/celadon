// Plays named scenes of the app in the simulator, against the demo. They are in App/Director.swift.
//   node ios/scripts/shots.ts <scene>... [--out folder]                  saves the pictures that they take
//   node ios/scripts/shots.ts --film <scene>... [--out folder] [--every seconds]
//                                                                        films them, with sheets of a frame every half second
// SIMULATOR names another iPhone than the newest Pro.
import { execFileSync, spawn, type ChildProcess } from 'node:child_process';
import { mkdirSync, readFileSync, readdirSync, rmSync } from 'node:fs';
import { createServer } from 'node:http';
import type { AddressInfo } from 'node:net';
import { join, relative, resolve } from 'node:path';
import { createInterface } from 'node:readline';
import { parseArgs } from 'node:util';
import { isSafeFolder } from '../../web/shots/folder.ts';
import { root, startDemo } from './demo.ts';

const ios = join(root, 'ios'), bundle = 'com.example.celadon';
const all = [...readFileSync(join(ios, 'App/Director.swift'), 'utf8').matchAll(/Scene\(name: "([^"]+)", about: "([^"]+)"/g)].map(([, name, about]) => ({ name, about }));
/** Frames on a sheet. */
const COLUMNS = 8, ROWS = 4;

function parse() {
  const { values: { film = false, out, every }, positionals } = parseArgs({ allowPositionals: true, options: { film: { type: 'boolean' }, out: { type: 'string', default: '.shots/ios' }, every: { type: 'string', default: '0.5' } } });
  const wrong = positionals.find((name) => name !== 'all' && !all.some((s) => s.name === name));
  if (wrong) throw new Error(`there is no scene ${wrong}`);
  if (!(Number(every) > 0)) throw new Error('--every takes a number of seconds');
  return { film, out: resolve(root, out), every: Number(every), scenes: all.map((s) => s.name).filter((name) => positionals.includes('all') || positionals.includes(name)) };
}

const run = (command: string, ...args: string[]) => execFileSync(command, args, { cwd: ios, stdio: ['ignore', 'pipe', 'inherit'], maxBuffer: 1 << 28 }).toString();
/** What it writes besides its answer is only worth reading if it fails, and then the error has it. */
const simctl = (...args: string[]) => execFileSync('xcrun', ['simctl', ...args], { stdio: 'pipe', maxBuffer: 1 << 28 }).toString();

function findPhone(): string {
  const { devices } = JSON.parse(simctl('list', 'devices', 'available', '-j')) as { devices: Record<string, { name: string; udid: string }[]> };
  const phones = Object.values(devices).flat().filter((d) => d.name.startsWith('iPhone')), wanted = process.env.SIMULATOR;
  const pros = phones.filter((d) => d.name.endsWith(' Pro')).sort((a, b) => a.name.localeCompare(b.name, 'en', { numeric: true }));
  const phone = wanted ? phones.find((d) => d.name === wanted) : pros.at(-1) ?? phones.at(-1);
  if (!phone) throw new Error(`the simulator has no ${wanted ?? 'iPhone'}. \`xcodebuild -downloadPlatform iOS\` installs them`);
  return phone.udid;
}

/** Records the screen until stop is called. */
async function record(phone: string, file: string) {
  const recording = spawn('xcrun', ['simctl', 'io', phone, 'recordVideo', '--codec=h264', '--force', file], { stdio: ['ignore', 'ignore', 'pipe'] });
  const ended = new Promise<void>((done) => recording.on('close', () => done()));
  await new Promise<void>((done, fail) => {
    createInterface(recording.stderr).on('line', (line) => { if (line.includes('Recording started')) done(); });
    recording.on('exit', () => fail(new Error('the simulator doesn’t record')));
  });
  return async () => {
    recording.kill('SIGINT');
    await ended;
  };
}

/** The frames of a film side by side, so that it can be checked without playing it. */
function makeSheets(film: string, every: number) {
  const name = film.replace(/\.mp4$/, '-frames');
  run('ffmpeg', '-loglevel', 'error', '-y', '-i', film, '-vf', `fps=1/${every},scale=200:-1,tile=${COLUMNS}x${ROWS}:padding=4`, `${name}-%02d.png`);
}

interface Play { scene: string; phone: string; demo: string; out: string; film: boolean; every: number }

/** Plays one scene. The app asks this for what it needs from outside: a situation of the demo, one of its buttons, or a picture. */
async function play({ scene, phone, demo, out, film, every }: Play) {
  const isOfScene = (file: string) => file === `${scene}.png` || file === `${scene}.mp4` || new RegExp(`^${scene}-(\\d\\d-.*|frames-\\d+)\\.png$`).test(file);
  // Whatever fails from here on must not look like a success of an earlier run.
  for (const file of readdirSync(out)) if (isOfScene(file) && film === /\.mp4$|-frames-/.test(file)) rmSync(join(out, file));

  let shots = 0, app: ChildProcess | undefined, stop: (() => Promise<void>) | undefined;
  const { promise: over, resolve: finish, reject: fail } = Promise.withResolvers<void>();
  const answer = async (what: string, words: string) => {
    if (what === 'ready') {
      if (film) stop = await record(phone, join(out, `${scene}.mp4`));
    } else if (what === 'start') {
      const { ok, status } = await fetch(`${demo}/demo/start/${words}`);
      if (!ok) throw new Error(`the demo didn’t start ${words} (${status})`);
      return demo;
    } else if (what === 'demo') {
      const { ok, status } = await fetch(`${demo}/demo/${words}`, { method: 'POST' });
      if (!ok) throw new Error(`the demo answered ${words} with ${status}`);
    } else if (what === 'shoot') {
      if (film) return;
      shots++;
      simctl('io', phone, 'screenshot', '--type=png', join(out, words ? `${scene}-${String(shots).padStart(2, '0')}-${words}.png` : `${scene}.png`));
    } else if (what === 'done') finish();
    else if (what === 'failed') fail(new Error(words));
    else throw new Error(`the app asked for ${what}`);
  };
  const director = createServer(async (request, response) => {
    let words = '';
    for await (const chunk of request) words += chunk;
    try {
      response.end(await answer(request.url!.slice(1), words) ?? '');
    } catch (error) {
      response.writeHead(500).end((error as Error).message);
      fail(error as Error);
    }
  });
  await new Promise<void>((done) => director.listen(0, '127.0.0.1', done));
  const late = setTimeout(() => fail(new Error('it took more than 3 minutes')), 180_000);
  try {
    const env = { ...process.env, SIMCTL_CHILD_CELADON_DIRECTOR: `http://127.0.0.1:${(director.address() as AddressInfo).port}`, SIMCTL_CHILD_CELADON_SCENE: scene };
    app = spawn('xcrun', ['simctl', 'launch', '--console-pty', '--terminate-running-process', phone, bundle], { env, stdio: ['ignore', 'ignore', 'inherit'] });
    app.on('exit', () => fail(new Error('the app ended')));
    await over;
  } finally {
    clearTimeout(late);
    await stop?.();
    app?.removeAllListeners('exit');
    try { simctl('terminate', phone, bundle); } catch { /* It has ended by itself. */ }
    director.closeAllConnections();
    director.close();
  }
  if (film) makeSheets(join(out, `${scene}.mp4`), every);
  for (const file of readdirSync(out).sort()) if (isOfScene(file) && film === /\.mp4$|-frames-/.test(file)) console.log(relative(process.cwd(), join(out, file)));
}

const { film, out, every, scenes } = parse();
if (!scenes.length) {
  console.log(`usage: just ${film ? 'ios-film' : 'ios-shots'} <scene>... [--out folder]${film ? ' [--every seconds]' : ''}\n\n${[...all, { name: 'all', about: 'Every scene' }].map(({ name, about }) => `  ${name.padEnd(12)}${about}`).join('\n')}`);
  process.exit();
}
if (!isSafeFolder(out)) throw new Error(`git doesn't ignore ${out}. Pictures show copyrighted cards, so use a folder in .shots/ or outside any repository`);
mkdirSync(out, { recursive: true });
run('scripts/simulator-build.sh');
const phone = findPhone();
simctl('bootstatus', phone, '-b');
simctl('status_bar', phone, 'override', '--time', '9:41', '--batteryState', 'charged', '--batteryLevel', '100');
simctl('install', phone, join(ios, 'build/simulator/Build/Products/Release-iphonesimulator/Celadon.app'));
const demo = await startDemo();
let failures = 0;
try {
  for (const scene of scenes) {
    try {
      await play({ scene, phone, demo: demo.address, out, film, every });
    } catch (error) {
      failures++;
      console.error(`${scene} failed: ${(error as Error).message}`);
    }
  }
} finally {
  await demo.stop();
}
process.exit(failures ? 1 : 0);
