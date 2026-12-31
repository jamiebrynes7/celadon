import { resolve } from 'node:path';
import { parseArgs } from 'node:util';
import { SIZES, STEP, type Size } from './page.ts';
import { scenes, type Scene } from './scenes.ts';

export class UsageError extends Error {}

type Look = { size: Size; isFlat: boolean };

/** What the command line asks for. out is a whole path. */
export type Order = Look & { scenes: Scene[]; out: string };

const names = scenes.map(({ name }) => name);

export function usage() {
  const widest = Math.max(...names.map((name) => name.length));
  return [
    'just shots <scene>... --out <folder> [--size iphone|desktop] [--flat]', '',
    '--size  iphone (402x812, touch) unless it says desktop (1280x800, mouse)',
    '--flat  the list for browsers without WebGL', '',
    'Scenes, or "all":',
    ...scenes.map(({ name, about, needsWebGL }) => `  ${name.padEnd(widest)}  ${about}${needsWebGL ? '. Not with --flat' : ''}`),
  ].join('\n');
}

/** Undefined if there is no scene, which asks for the list. base is where a relative folder is. */
export function parse(args: string[], base: string): Order | undefined {
  let parsed;
  try {
    parsed = parseArgs({ args, allowPositionals: true, options: { out: { type: 'string' }, size: { type: 'string', default: 'iphone' }, flat: { type: 'boolean', default: false } } });
  } catch (error) {
    throw new UsageError((error as Error).message);
  }
  const { positionals, values: { out, size, flat: isFlat } } = parsed;
  if (!positionals.length) return undefined;
  if (!out) throw new UsageError('--out is missing');
  if (!Object.hasOwn(SIZES, size)) throw new UsageError(`there is no size ${size}`);
  const unknown = positionals.filter((name) => name !== 'all' && !names.includes(name));
  if (unknown.length) throw new UsageError(`there is no scene ${unknown.join(', ')}`);

  const isAll = positionals.includes('all');
  const asked = scenes.filter(({ name, needsWebGL }) => (isAll ? !(isFlat && needsWebGL) : positionals.includes(name)));
  const impossible = isFlat ? asked.filter(({ needsWebGL }) => needsWebGL) : [];
  if (impossible.length) throw new UsageError(`without WebGL there is no ${impossible.map(({ name }) => name).join(', ')}`);
  return { scenes: asked, out: resolve(base, out), size: size as Size, isFlat };
}

const ending = ({ size, isFlat }: Look) => `${size === 'iphone' ? '' : `.${size}`}${isFlat ? '.flat' : ''}.png`;

/** The files of a scene's pictures. Those with a step are numbered, so that they sort in the order they were taken. */
export function fileNames(scene: string, look: Look, steps: string[]) {
  return steps.map((step, i) => `${scene}${step && `-${String(i + 1).padStart(2, '0')}-${step}`}${ending(look)}`);
}

/** Whether a file is a picture of the scene in the same size and kind, from an earlier run. */
export function isPictureOf(scene: string, look: Look, file: string) {
  if (!file.startsWith(scene) || !file.endsWith(ending(look))) return false;
  const step = file.slice(scene.length, -ending(look).length);
  return step === '' || /^-\d\d-/.test(step) && STEP.test(step.slice(4));
}
