// Draws the stills of ios/compare with the web game's own modules, to compare the Metal port with. See ios/scripts/compare.ts.
import wrinkleUrl from '../src/assets/wrinkle.webp';
import { Card, CARD_T, light } from '../src/gl/card.ts';
import { Pack } from '../src/gl/pack.ts';
import { PACK_H, PACK_W } from '../src/gl/size.ts';
import { MouthLight } from '../src/gl/stage.ts';
import { World } from '../src/opening/world.ts';

const canvas = document.querySelector('canvas')!;
const world: any = new World(canvas);
const folder = new URLSearchParams(location.search).get('art')!;
const info = await (await fetch(`${folder}/pack.json`)).json();
const load = (name: string, kind?: 'data') => world.textures.load(`${folder}/${name}`, kind);
const wrinkle = await world.textures.load(wrinkleUrl, 'data');
const [front, back, cardBack] = await Promise.all([load(info.front), load(info.back), load(info.cardBack)]);
const arts = await Promise.all(info.cards.map(async (c: any) => [await load(c.image), c.mask && await load(c.mask, 'data')]));
world.sparks.points.visible = false;

(window as any).draw = (still: any) => {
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
