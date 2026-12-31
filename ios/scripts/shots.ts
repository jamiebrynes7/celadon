// Takes pictures of named scenes of the app in the simulator: node ios/scripts/shots.ts [scene...] [--out folder]
// SIMULATOR names another iPhone than the newest Pro.
import { execFileSync, spawn } from 'node:child_process';
import { mkdirSync, readFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { createInterface } from 'node:readline';
import { isSafeFolder } from '../../web/shots/folder.ts';

const ios = resolve(import.meta.dirname, '..');
const all = [...readFileSync(join(ios, 'Game/Scenes.swift'), 'utf8').matchAll(/GameScene\(name: "([^"]+)", about: "([^"]+)"/g)].map(([, name, about]) => ({ name, about }));
const args = process.argv.slice(2), at = args.indexOf('--out');
const out = resolve(at < 0 ? '.shots/ios' : args.splice(at, 2)[1]);
const wrong = args.find((name) => name !== 'all' && !all.some((s) => s.name === name));
if (!args.length || wrong) {
  if (wrong) console.error(`There is no scene ${wrong}.`);
  console.error(`usage: just ios-shots <scene>... [--out folder]\n\n  ${'all'.padEnd(16)}every scene\n${all.map(({ name, about }) => `  ${name.padEnd(16)}${about}`).join('\n')}`);
  process.exit(2);
}
if (!isSafeFolder(out)) throw new Error(`git doesn't ignore ${out}. Pictures show copyrighted cards`);
mkdirSync(out, { recursive: true });

const run = (command: string, ...args: string[]) => execFileSync(command, args, { cwd: ios, stdio: ['ignore', 'pipe', 'inherit'], maxBuffer: 1 << 28 }).toString();
const simctl = (...args: string[]) => run('xcrun', 'simctl', ...args);
const { devices } = JSON.parse(simctl('list', 'devices', 'available', '-j'));
const phones = Object.values<any[]>(devices).flat().filter((d) => d.name.startsWith('iPhone'));
const phone = process.env.SIMULATOR ? phones.find((d) => d.name === process.env.SIMULATOR) : phones.filter((d) => / Pro$/.test(d.name)).sort((a, b) => a.name.localeCompare(b.name, 'en', { numeric: true })).at(-1) ?? phones.at(-1);
if (!phone) throw new Error('there is no such iPhone in the simulator. `xcodebuild -downloadPlatform iOS` installs them');

run('scripts/project.sh');
run('xcodebuild', '-project', 'Celadon.xcodeproj', '-scheme', 'Celadon', '-configuration', 'Release', '-destination', `id=${phone.udid}`, '-derivedDataPath', 'build/derived', '-quiet', 'CODE_SIGNING_ALLOWED=NO', 'build');
const app = join(ios, 'build/derived/Build/Products/Release-iphonesimulator/Celadon.app');
const bundle = run('/usr/libexec/PlistBuddy', '-c', 'Print CFBundleIdentifier', join(app, 'Info.plist')).trim();
simctl('bootstatus', phone.udid, '-b');
simctl('install', phone.udid, app);
for (const { name } of all.filter((s) => args.includes('all') || args.includes(s.name))) {
  const launched = spawn('xcrun', ['simctl', 'launch', '--console-pty', '--terminate-running-process', phone.udid, bundle, '-scene', name], { stdio: ['ignore', 'pipe', 'inherit'] });
  await new Promise<void>((done, fail) => {
    const late = setTimeout(() => fail(new Error(`the scene ${name} didn't come`)), 30_000);
    createInterface(launched.stdout).on('line', (line) => { if (line.includes(`posing ${name}`)) { clearTimeout(late); done(); } });
    launched.on('exit', () => fail(new Error('the app ended')));
  });
  simctl('io', phone.udid, 'screenshot', '--type=png', join(out, `${name}.png`));
  simctl('terminate', phone.udid, bundle);
  console.log(join(out, `${name}.png`));
}
