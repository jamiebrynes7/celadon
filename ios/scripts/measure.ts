// Times each frame of the app on a phone while it plays scenes of App/Director.swift against the demo, and prints how smooth it was.
// phone.sh starts it, once the build for measuring is on the phone.
//   node ios/scripts/measure.ts <phone> <bundle> [scene]... [--out folder]
import { execFileSync } from 'node:child_process';
import { mkdirSync, writeFileSync } from 'node:fs';
import { createServer, request as ask } from 'node:http';
import type { AddressInfo } from 'node:net';
import { networkInterfaces } from 'node:os';
import { join, resolve } from 'node:path';
import { parseArgs } from 'node:util';
import { root, startDemo } from './demo.ts';
import { direct } from './director.ts';

const USUAL = ['switches', 'scrolling', 'pages', 'opening'];

const { values: { out }, positionals: [phone, bundle, ...named] } = parseArgs({ allowPositionals: true, options: { out: { type: 'string', default: 'ios/build/frames' } } });
const folder = resolve(root, out);

/** This computer's address on the local network, for the phone. */
function findHost(): string {
  const found = Object.entries(networkInterfaces()).filter(([name]) => name.startsWith('en')).flatMap(([, all]) => all ?? []).find((a) => a.family === 'IPv4' && !a.internal && !a.address.startsWith('169.254.'));
  if (!found) throw new Error('this Mac is on no network that the phone could reach it by');
  return found.address;
}

/** Hands on what the phone asks the demo, which only listens on this computer. */
async function open(demo: string, host: string) {
  const door = createServer((from, to) => {
    const on = ask(demo + from.url, { method: from.method, headers: from.headers }, (answer) => {
      to.writeHead(answer.statusCode!, answer.headers);
      answer.pipe(to);
    });
    on.on('error', () => to.destroy());
    from.pipe(on);
  });
  await new Promise<void>((done) => door.listen(0, host, done));
  return { address: `http://${host}:${(door.address() as AddressInfo).port}`, close() { door.closeAllConnections(); door.close(); } };
}

function launch(scene: string, director: string) {
  const environment = { CELADON_DIRECTOR: director, CELADON_SCENE: scene };
  try {
    execFileSync('xcrun', ['devicectl', 'device', 'process', 'launch', '--terminate-existing', '--device', phone, '--environment-variables', JSON.stringify(environment), bundle], { stdio: 'pipe' });
  } catch (error) {
    // Its words have the IDs of the phone and the app.
    writeFileSync(join(root, 'ios/build/launch.log'), String((error as { stderr?: Buffer }).stderr ?? error));
    throw new Error("the app didn't start. Is the phone unlocked? ios/build/launch.log says why. It may have IDs and names, so don't share it");
  }
}

/** In milliseconds. shown is since the moment began, and missing for a frame that never came on the screen. worked is how long the main thread had worked since then, and drawn how long the GPU took. isFirst marks the first picture of a tab that came into view. */
interface Frame { shown?: number; worked: number; drawn: number; isFirst: boolean; isResting: boolean }
/** What Measured in App/Director.swift tells of a moment. rate is how many frames the screen can show in a second. */
interface Shown { name: string; rate: number; frames: Frame[] }

/** When each frame came, in order. */
const arrivals = ({ frames }: Shown) => frames.filter((f) => f.shown !== undefined).sort((a, b) => a.shown! - b.shown!);

/** When a new tab was surely there: with the first frame that came after its first picture, as iOS gives no time for that one. Infinity if none came, and undefined if there was no new tab. */
function newTab(shown: Shown): number | undefined {
  const first = shown.frames.findIndex((f) => f.isFirst);
  return first < 0 ? undefined : arrivals({ ...shown, frames: shown.frames.slice(first) })[0]?.shown ?? Infinity;
}

/** How long each frame stayed that came while something moved. */
function gaps(shown: Shown): number[] {
  const came = arrivals(shown);
  return came.slice(1).flatMap((frame, i) => came[i].isResting ? [] : [frame.shown! - came[i].shown!]);
}

const sum = (numbers: number[]) => numbers.reduce((a, b) => a + b, 0);

function report(shown: Shown[]) {
  const all = shown.map((s) => {
    // A frame is late if it takes more than half of another one.
    const frame = 1000 / s.rate, kept = gaps(s), late = kept.filter((g) => g > frame * 1.5), works = s.frames.map((f, i) => f.worked - (s.frames[i - 1]?.worked ?? 0));
    return { name: s.name, newTab: newTab(s), frames: kept.length, late: late.length, lost: sum(late.map((g) => g - frame)), longest: Math.max(0, ...kept), busy: sum(works), busiest: Math.max(0, ...works), drawn: Math.max(0, ...s.frames.map((f) => f.drawn)) };
  });
  console.table(Object.fromEntries([...new Set(all.map((m) => m.name))].map((name) => {
    const these = all.filter((m) => m.name === name), tabs = these.flatMap((m) => m.newTab ?? []);
    const mean = (pick: (m: typeof these[number]) => number) => +(sum(these.map(pick)) / these.length).toFixed(1), most = (pick: (m: typeof these[number]) => number) => +Math.max(...these.map(pick)).toFixed(1);
    return [name, {
      times: these.length, 'new tab by ms': !tabs.length ? '' : tabs.includes(Infinity) ? 'never' : +(sum(tabs) / tabs.length).toFixed(1), frames: mean((m) => m.frames), 'late frames': mean((m) => m.late), 'lost ms': mean((m) => m.lost), 'longest ms': most((m) => m.longest),
      'main busy ms': mean((m) => m.busy), 'busiest frame ms': most((m) => m.busiest), 'longest gpu ms': most((m) => m.drawn),
    }];
  })));
}

mkdirSync(folder, { recursive: true });
const host = findHost(), demo = await startDemo();
const door = await open(demo.address, host);
try {
  for (const scene of named.length ? named : USUAL) {
    const shown: Shown[] = [];
    await direct({
      demo: door.address, host,
      measured(words) { shown.push(JSON.parse(words)); },
      launch(director) {
        launch(scene, director);
        return () => {};
      },
    });
    writeFileSync(join(folder, `${scene}.json`), JSON.stringify(shown));
    console.log(`\n${scene}`);
    report(shown);
  }
} finally {
  door.close();
  await demo.stop();
}
