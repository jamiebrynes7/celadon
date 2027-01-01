// Draws the stills of ios/compare with the web game's own modules, to compare the Metal port with. See ios/scripts/compare.ts.
import * as THREE from 'three';
import wrinkleUrl from '../src/assets/wrinkle.webp';
import { CollectionPhase } from '../src/collection/collection-phase.ts';
import { Art } from '../src/gl/art.ts';
import { Ball } from '../src/gl/ball.ts';
import { Card, CARD_T, light } from '../src/gl/card.ts';
import { Pack } from '../src/gl/pack.ts';
import { PACK_H, PACK_W } from '../src/gl/size.ts';
import { MouthLight } from '../src/gl/stage.ts';
import { Leak, Shadow } from '../src/home/pack-light.ts';
import { MIDDLE, layOutHome } from '../src/home/layout.ts';
import { ShelfPack } from '../src/home/shelf-pack.ts';
import { TABLE, Table, Veil } from '../src/home/table.ts';
import { World } from '../src/opening/world.ts';
import { Hanger } from '../src/store/hanger.ts';
import { NEAR_Z, layOutStore } from '../src/store/layout.ts';
import { Peg, Wall } from '../src/store/rack.ts';
import { Shade, Stock } from '../src/store/stock.ts';

const canvas = document.querySelector('canvas')!;
const world: any = new World(canvas);
const folder = new URLSearchParams(location.search).get('art')!;
const info = await (await fetch(`${folder}/pack.json`)).json();
const load = (name: string, kind?: 'data') => world.textures.load(`${folder}/${name}`, kind);
const wrinkle = await world.textures.load(wrinkleUrl, 'data');
const [front, back, cardBack] = await Promise.all([load(info.front), load(info.back), load(info.cardBack)]);
const arts = await Promise.all(info.cards.map(async (c: any) => [await load(c.image), c.mask && await load(c.mask, 'data')]));
world.sparks.points.visible = false;

const table = new Table(), ball = new Ball(), veil = new Veil(), below = new THREE.Group(), over = new THREE.Group();
below.renderOrder = -90;
ball.setOrder(-80);
over.renderOrder = -20;
below.add(table.mesh);
over.add(veil.mesh);

/** The height of the tabs, as an app. */
const TABS = 89;

/** The table with the ball, the packs on it and the veil, as the web game's Catcher puts them together. */
function putTable(still: any, time: number, added: any[]) {
  const { view } = world, { apart = 0, shift = 0, lit = 0 } = still.table, layout = layOutHome(view, 2, true, TABS), { ball: { x, y, r } } = layout;
  table.place(view, layout);
  [table.u.uApart.value, table.u.uShift.value, table.u.uLit.value] = [apart, shift, lit];
  const { open = 0, wobble = 0, lit: inside = 0, button = 0, fan = 0, burst = 0, tilt = [0, 0] } = still.ball;
  ball.group.position.set(x, y, TABLE);
  ball.group.scale.setScalar(r);
  ball.pose(open, wobble);
  [ball.u.uLit.value, ball.u.uButton.value, ball.u.uFan.value, ball.u.uBurst.value, ball.u.uTime.value] = [inside, button, fan, burst, time];
  ball.u.uTilt.value.set(tilt[0], tilt[1]);
  added.push(below, ball.group);
  if (still.veil) {
    veil.place(view, layout);
    [veil.u.uDark.value, veil.u.uCover.value] = still.veil;
    veil.u.uColour.value.setRGB(1, 0.98, 0.91);
    veil.step();
    added.push(over);
  }
  for (const g of added) world.scene.add(g);
  for (const { position, rotation, s, order, lift, dark = 1, seen = 0, leak, isLight = false, squeeze = 0 } of still.lying ?? []) {
    const shelf = new ShelfPack(world.scene, wrinkle, front, back), { group } = shelf.pack;
    shelf.showProgress(11, seen, cardBack);
    Object.assign(shelf.to, { x: position[0], y: position[1], z: position[2], rx: rotation[0], ry: rotation[1], rz: rotation[2], s });
    shelf.snap();
    group.scale.set(s * (1 - 0.65 * squeeze), s * (1 + 0.3 * squeeze), s);
    shelf.order = order;
    shelf.isLight = isLight;
    new Shadow(shelf).lift(lift, dark);
    if (leak) {
      const l = new Leak();
      [l.u.uLeak.value, l.u.uRise.value, l.u.uTurned.value, l.u.uDrawn.value] = leak;
      l.u.uTime.value = time;
      group.add(l.mesh);
    }
    added.push(group);
  }
}

/** The wall with what hangs on it, as the web game's StorePhase puts it together. */
function putStore({ scroll, swing, near, pegs }: any, added: any[]) {
  const { view } = world, layout = layOutStore(view, pegs.length, TABS), { s, pitch, pegs: [y] } = layout, rack = new THREE.Group(), wall = new Wall();
  wall.place(view, layout, scroll, MIDDLE);
  rack.position.x = -scroll;
  added.push(wall.mesh, rack);
  pegs.forEach(({ set, label, shade, colour = 0, turn = 0, before, seen, needed }: any, i: number) => {
    const x = i * pitch;
    let on: Hanger | Stock;
    if (before) {
      on = new Hanger(colour, { before, progress: seen === undefined ? undefined : { seen, needed } });
      on.turn(1);
      (on as any).spin.x = turn;
    } else {
      on = new Stock();
      (on as any).lean = [0.05, -0.04, 0.06];
    }
    on.step(0, swing);
    const peg = new Peg(set, on.group, label === 'price' ? 60 : label);
    peg.step(0, swing, 1, false);
    peg.group.position.set(x, y, 0);
    peg.group.scale.setScalar(s);
    rack.add(peg.group);
    if (before) return;
    const shelf = new ShelfPack(rack, wrinkle, front, back), hang = PACK_H / 2 - 0.3, { near: at } = layout;
    Object.assign(shelf.to, near && !i ? { x: scroll + at.x, y: at.y, z: NEAR_Z, rx: near[0], ry: near[1], rz: near[2], s: at.s }
      : { x: x + Math.sin(swing) * hang * s, y: y - Math.cos(swing) * hang * s, z: 0, rx: 0.02, ry: swing * 0.9, rz: swing, s });
    shelf.snap();
    if (shade) {
      const own = new Shade();
      (own as any).uShade.value = shade;
      shelf.pack.group.add(own.mesh);
    }
  });
  if (near) {
    const dark = new THREE.Mesh(new THREE.PlaneGeometry(view.w * 1.4, view.h * 1.4), new THREE.MeshBasicMaterial({ color: 0x02080a, transparent: true, opacity: 0.62, depthWrite: false }));
    dark.position.set(0, MIDDLE, 2.2);
    dark.renderOrder = 15;
    added.push(dark);
  }
  world.scene.add(...added);
}

/** Answers with the files in the folder, where the server would have paths. */
const filed = (from: any): any => typeof from === 'string' ? (from.endsWith('.webp') ? `${folder}/${from}` : from)
  : Array.isArray(from) ? from.map(filed) : from && typeof from === 'object' ? Object.fromEntries(Object.entries(from).map(([name, value]) => [name, filed(value)])) : from;
const shelf = filed(await (await fetch(`${folder}/shelf.json`)).json());

/** The collection's own phase, after all that the still has the player do. */
async function playCollection(steps: any[]) {
  const collection: any = new Proxy({ root: {}, focused: -1 } as any, { get: (own, name) => own[name] ?? (() => {}) });
  const ui: any = { tabs: { height: TABS }, title() {}, say() {}, announce() {}, collection }, phase = new CollectionPhase(world, ui, new Art(world.textures)), { scene } = world;
  localStorage.clear();
  world.time = 0;
  const step = (dt: number) => {
    world.time += dt;
    phase.step(dt);
    world.textures.uploadNext();
  };
  /** Until the pictures are there that it asked for. */
  const load = async () => {
    for (let quiet = 0; quiet < 12; quiet = (phase as any).open?.pages.painting || (phase as any).loading !== undefined ? 0 : quiet + 1) {
      step(0);
      await new Promise((done) => setTimeout(done, 25));
    }
  };
  phase.enter();
  phase.show({ ...shelf.collection, binders: new Map(Object.entries(shelf.binders)) });
  for (const { spine, pocket, turn, drag, seconds } of steps) {
    if (spine !== undefined) collection.onSpine(spine);
    if (pocket !== undefined) collection.onPocket(pocket);
    if (turn !== undefined) collection.onTurn(turn);
    if (drag) phase.hold(world.at(drag[0], drag[1]))!.move({ dx: drag[2], dy: 0 } as any);
    await load();
    for (let i = 0; i < Math.round(seconds * 60); i++) {
      step(1 / 60);
      if (i === 1) await load();
    }
  }
  return (phase as any).root as typeof scene;
}

(window as any).draw = async (still: any) => {
  const { pack, card, inside, time = 3, tint = [0.18, 0.42, 0.36], dark = 0, flash = 0 } = still, added: any[] = [];
  const put = (index: number, [x, y, z]: number[], r: number[], s: number, bend = 0, dim = 1) => {
    const c = new Card(cardBack, 'starlight');
    c.setArt(arts[index][0], arts[index][1]);
    c.group.position.set(x, y, z);
    c.group.rotation.set(r[0], r[1], r[2]);
    c.group.scale.setScalar(s);
    c.bend.value = bend;
    c.dim.value = dim;
    world.scene.add(c.group);
    added.push(c.group);
    return c.group;
  };
  light.uLight.value.set(...(still.light ?? [0, 0]) as [number, number]);
  world.scene.environmentRotation.set(...(still.environment ?? [0, 0, 0]));
  if (pack) {
    const p = new Pack(wrinkle);
    p.setArt(front, back);
    p.uniforms.uTear.value = pack.isTorn ? 1.06 : 0;
    p.strip.visible = !pack.isTorn;
    p.layered = inside !== undefined;
    p.group.position.set(0, 0.35, 0);
    p.group.rotation.set(pack.rotation[0], pack.rotation[1], pack.rotation[2]);
    if (pack.glow) {
      const m = new MouthLight();
      m.mesh.position.set(0, PACK_H * 0.4 + 4.5, 0);
      m.u.uFrom.value = -PACK_W * 0.44; m.u.uTo.value = PACK_W * 0.5; m.u.uK.value = pack.glow; m.u.uTime.value = time;
      p.group.add(m.mesh);
    }
    world.scene.add(p.group);
    added.push(p.group);
    p.group.updateMatrixWorld();
    if (inside !== undefined) arts.forEach((_, i) => {
      const g = put(i, [0, -0.45 + inside, (5 - i) * CARD_T * 0.5], [0, Math.PI, 0], 0.97);
      p.group.localToWorld(g.position);
      g.rotation.set(pack.rotation[0], pack.rotation[1] + Math.PI, pack.rotation[2]);
    });
  }
  if (card) put(card.index, [0, 0.35, 0], card.rotation, 1, card.bend, card.dim);
  world.backdrop.mesh.visible = !still.table && !still.store && !still.collection;
  if (still.collection) added.push(await playCollection(still.collection));
  if (still.store) putStore(still.store, added);
  if (still.table) putTable(still, time, added);
  world.burst.mesh.visible = !!still.burst;
  if (still.burst) {
    const { u } = world.burst;
    [u.uT.value, u.uCharge.value, u.uK.value] = still.burst;
    u.uC.value.setRGB(1, 0.8, 0.42);
    u.uTime.value = time;
  }
  const { u } = world.backdrop;
  u.uTint.value.setRGB(...tint as [number, number, number]);
  u.uTime.value = time; u.uAspect.value = innerWidth / innerHeight; u.uTilt.value.set(0, 0); u.uDark.value = dark; u.uFlash.value = flash;
  world.camera.position.set(0, 0.2, world.distance);
  world.gl.render(world.scene, world.camera);
  const url = canvas.toDataURL('image/png');
  for (const g of added) world.scene.remove(g);
  return url;
};
document.body.dataset.ready = 'yes';
