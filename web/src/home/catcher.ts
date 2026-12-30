import * as THREE from 'three';
import { isCalm } from '../calm.ts';
import { clamp, ease } from '../easing.ts';
import { Ball } from '../gl/ball.ts';
import { TRAVEL } from '../gl/size.ts';
import type { World } from '../opening/world.ts';
import { Catch, type Beat, type Moment } from './catch.ts';
import type { HomeLayout } from './layout.ts';
import { Leak, unseenShadow } from './pack-light.ts';
import type { ShelfPack } from './shelf-pack.ts';
import { TABLE, Table, Veil } from './table.ts';

/** How high above the table the player holds a pack. */
export const HELD = 3;
/** Seconds that a pack takes to the ball when it was tapped. */
const FLIGHT = 0.55;

const LIGHT = new THREE.Color(1, 0.98, 0.91), DARK = new THREE.Color(0.024, 0.04, 0.038);
const AT_REST: Moment = { open: 0, glow: 0, drop: 0, isInside: false, wobble: 0, button: 0, swell: 0, cover: 0 };

/** The table with the ball on it, and all that they do with the pack that the player holds, places or taps. */
export class Catcher {
  private world: World;
  private table = new Table();
  readonly ball = new Ball();
  private veil = new Veil();
  private leak = new Leak();
  private layout: HomeLayout;

  /** 0 to 1: how close the held pack is, and the same as it can be seen. */
  near = 0;
  private charge = 0;
  private going?: Catch;
  private open = 0;
  private wobble = 0;
  private button = 0;
  private sparks = 0;
  private spark = new THREE.Color();

  /** What moves with the table goes into root. The veil stays, because the opening comes out of it. */
  constructor(world: World, root: THREE.Object3D, layout: HomeLayout) {
    this.world = world;
    this.layout = layout;
    const below = new THREE.Group(), over = new THREE.Group();
    // Below the packs of every order, but for the one in the player's hand.
    below.renderOrder = -90;
    this.ball.setOrder(-80);
    over.renderOrder = -20;
    below.add(this.table.mesh);
    // The first pack comes later, but the shader of its shadow is made ahead too.
    below.add(unseenShadow());
    over.add(this.veil.mesh);
    // There until the first step, so that its shader is made ahead.
    this.ball.group.add(this.leak.mesh);
    root.add(below, this.ball.group);
    world.scene.add(over);
  }

  /** A pack is on its way to the ball, or in it. */
  get isCatching() {
    return !!this.going;
  }

  place(view: { w: number; h: number }, layout: HomeLayout) {
    const { ball: { x, y, r } } = this.layout = layout;
    this.table.place(view, layout);
    this.veil.place(view, layout);
    this.ball.group.position.set(x, y, TABLE);
    this.ball.group.scale.setScalar(r);
  }

  /** How close a point is to the ball: 0 is too far to let go of a pack there. */
  nearness(x: number, y: number) {
    const { ball } = this.layout;
    return clamp(1.75 - Math.hypot(x - ball.x, y - ball.y) / ball.r, 0, 1);
  }

  /** Whether the ball takes a pack that is let go now. */
  get takes() {
    return this.near > 0.4;
  }

  /** The ball takes the pack. One that is torn is only passed on to the opening. */
  take({ isTorn }: ShelfPack) {
    // One that was dragged here may still be on its way after the finger, but it needn't fly.
    this.going = new Catch(isTorn ? 'carryOn' : 'catch', isCalm(), this.takes ? 0 : FLIGHT);
  }

  answer() {
    this.going?.answer();
  }

  refuse() {
    this.going?.refuse();
  }

  skip() {
    this.going?.skip();
  }

  /** How much there is of the pack's shadow. Light casts none, and nor does what the opening has covered. */
  get shade() {
    const { glow, cover } = this.going?.moment ?? AT_REST;
    return 1 - Math.max(glow, cover);
  }

  get isOver() {
    return !!this.going?.isOver;
  }

  get isLetOut() {
    return !!this.going?.isLetOut;
  }

  /** The pack is on its way back, or the opening has it. It looks like any other again. */
  letGo(shelf?: ShelfPack) {
    if (shelf) {
      Object.assign(shelf.rattle, { x: 0, y: 0, rz: 0 });
      shelf.squeeze = 0;
      shelf.isLight = false;
      shelf.pack.group.visible = true;
    }
    this.going = undefined;
    this.near = 0;
  }

  /** Where the pack is that the ball takes. */
  private aim(shelf: ShelfPack, { drop, open }: Moment, dt: number) {
    const { layout: { ball }, going } = this, { to } = shelf, time = isCalm() ? 0 : this.world.time;
    if (going!.isFlying) {
      Object.assign(to, { x: ball.x, y: ball.y, z: HELD, s: ball.s, rx: 0, ry: clamp((ball.x - shelf.pack.group.position.x) * 0.1, -0.4, 0.4), rz: 0 });
      shelf.rate += (9 - shelf.rate) * ease(12, dt);
      return;
    }
    shelf.rate = 30;
    const hop = Math.min(open, 1) * (1 - drop);
    Object.assign(to, {
      x: ball.x, y: ball.y + 0.12 * ball.r * hop, z: HELD * (1 - drop) + hop * 0.9 + TABLE * drop + 0.11 * ball.r * drop,
      s: ball.s * (1 + 0.1 * hop) * (1 - drop) + 0.03 * drop,
      rx: -0.16 * hop, ry: Math.sin(time * 2.4) * 0.08 * (1 - drop), rz: -0.035 * (1 - drop),
    });
  }

  /** Moves everything on. onDark hears how dark the room is, and shelf is the pack that the player holds or the ball takes. */
  step(dt: number, onDark: (dark: number) => void, shelf?: ShelfPack) {
    const { world, layout: { ball: place }, going, ball, table, veil, leak } = this, { time, lean } = world, calm = isCalm();
    const beats = going?.step(dt) ?? [], moment = going?.moment ?? AT_REST;
    if (shelf && going) {
      this.aim(shelf, moment, dt);
      this.near = this.nearness(shelf.pack.group.position.x, shelf.pack.group.position.y);
    }
    this.charge += ((shelf ? this.near : 0) - this.charge) * ease(9, dt);
    const { charge } = this, isShut = !going || going.isFlying;
    // Only what trembles in the player's hand, before the ball has it.
    const hold = isShut ? charge : 0;

    // It moves by itself while a pack is caught, and otherwise only goes back.
    this.open = going ? moment.open : this.open * (1 - ease(13, dt));
    this.wobble += (moment.wobble - this.wobble) * ease(going ? 45 : 20, dt);
    this.button += (Math.max(moment.button, 0.85 * hold) - this.button) * ease(22, dt);
    const { open } = this, { u } = ball;
    ball.pose(open, this.wobble);
    const jitter = calm ? 0 : hold * hold * 0.014 + moment.swell * (1 - Math.min(1, open)) * 0.012;
    ball.group.position.x = place.x + Math.sin(time * 88) * jitter * place.r;
    ball.group.position.y = place.y + Math.cos(time * 73) * jitter * place.r * 0.8;
    ball.group.scale.setScalar(place.r * (1 + 0.05 * moment.swell * (1 - Math.min(1, open))));
    ball.group.rotation.set(lean.x * 0.2, lean.y * 0.2, 0);

    const beat = calm ? 0.8 : 0.76 + 0.24 * Math.sin(time * 7), inside = Math.min(1, open) * 0.85 + 0.55 * moment.swell;
    u.uLit.value = Math.max(inside, 0.8 * hold * beat);
    u.uButton.value = this.button * (going ? 1 : 0.85 + 0.15 * beat);
    u.uFan.value = Math.min(1, inside + 0.62 * hold * hold);
    u.uBurst.value = moment.swell * Math.max(0, open - 0.1);
    u.uTime.value = calm ? 0 : time;
    u.uTilt.value.set(lean.y + open * 0.2, -lean.x);
    table.u.uApart.value = open * TRAVEL * place.r;
    table.u.uShift.value = ball.shift * place.r;
    table.u.uLit.value = Math.min(1, inside + 0.5 * hold * beat);
    veil.u.uDark.value = charge;
    if (going) {
      veil.u.uCover.value = moment.cover;
      veil.u.uColour.value.copy(calm ? DARK : LIGHT);
    } else veil.u.uCover.value = Math.max(0, veil.u.uCover.value - dt / 0.35);
    veil.step();
    onDark(Math.min(1, charge * 0.8 + moment.cover));

    if (shelf) this.lightPack(shelf, moment, dt);
    else this.dim(dt);
    leak.u.uTime.value = calm ? 0 : time;
    this.play(beats, calm);
  }

  /** The pack rattles and leaks light, and sparks are pulled into it. */
  private lightPack(shelf: ShelfPack, { glow, drop, isInside, swell }: Moment, dt: number) {
    const { charge, leak, world: { time, sparks }, layout: { ball }, going } = this, { group } = shelf.pack, up = 1 - drop;
    if (leak.mesh.parent !== group) group.add(leak.mesh);
    group.visible = !isInside;
    const rattle = isCalm() ? 0 : charge * charge * up;
    Object.assign(shelf.rattle, { x: Math.sin(time * 83) * rattle * 0.06, y: Math.cos(time * 71) * rattle * 0.06, rz: Math.sin(time * 67) * rattle * 0.017 });
    leak.u.uLeak.value = charge * charge * 0.85 * up;
    leak.u.uRise.value = swell * (isCalm() ? 0.45 : 1);
    leak.u.uTurned.value = glow;
    leak.u.uDrawn.value = drop;
    shelf.isLight = glow > 0.99;
    leak.mesh.visible = !isInside && leak.u.uLeak.value + swell + glow > 0.01;
    // The light gets long and thin as it is drawn in.
    shelf.squeeze = isCalm() ? 0 : Math.sin(Math.PI * Math.sqrt(drop));

    if (!isCalm() && charge > 0.15 && drop < 0.7) this.sparks += dt * charge * (going ? 200 + 300 * glow : 110);
    for (; this.sparks > 1; this.sparks--) {
      const a = Math.random() * Math.PI * 2, r = ball.r * (0.5 + 0.7 * Math.random());
      sparks.emit(1, () => [ball.x + Math.cos(a) * r, ball.y + Math.sin(a) * r, 1.2], () => [-Math.sin(a) * 2.1, Math.cos(a) * 2.1 + 1, 0.5], this.tint(), { size: 0.5, span: 1, drag: 1.6, fall: 0, to: group.position });
    }
  }

  /** Once the opening has the pack, its light goes out. */
  private dim(dt: number) {
    const { leak } = this;
    leak.u.uLeak.value *= 1 - ease(8, dt);
    leak.u.uRise.value *= 1 - ease(6, dt);
    leak.u.uTurned.value = 0;
    if (leak.u.uLeak.value + leak.u.uRise.value < 0.01) leak.mesh.removeFromParent();
  }

  /** The colour of a spark is one of the foil's. */
  private tint() {
    return this.spark.setHSL(Math.random(), 0.9, 0.62);
  }

  private play(beats: Beat[], calm: boolean) {
    const { world, layout: { ball: { x, y, r } } } = this;
    for (const beat of beats) {
      if (beat === 'open') navigator.vibrate?.(12);
      if (beat === 'shut') navigator.vibrate?.(24);
      if (beat === 'wobble') navigator.vibrate?.(10);
      if (beat === 'click') navigator.vibrate?.([8, 30, 12]);
      if (beat === 'burst') navigator.vibrate?.([20, 30, 40]);
      if (calm) continue;
      if (beat === 'shut') {
        world.shake.v += 7;
        world.punch.v += 0.5;
      }
      if (beat === 'click') for (const i of [-1, 0, 1]) {
        const a = Math.PI / 2 - i * 0.62;
        world.sparks.emit(1, () => [x + Math.cos(a) * r * 0.75, y + Math.sin(a) * r * 0.75, 1.5], () => [Math.cos(a) * 5, Math.sin(a) * 5, 0], this.spark.setRGB(1, 0.86, 0.4), { size: 2.6, span: 0.7, drag: 3, fall: 0 });
      }
      if (beat === 'burst') {
        world.shake.v += 12;
        world.punch.v += 1.2;
        for (let i = 0; i < 170; i++) {
          const a = Math.random() * Math.PI * 2, v = 4 + Math.random() * 17;
          world.sparks.emit(1, () => [x + Math.cos(a) * r * 0.3, y + Math.sin(a) * r * 0.4, 2], () => [Math.cos(a) * v, Math.sin(a) * v, Math.random() * 5], this.tint(), { size: 0.9, span: 1.1, drag: 2.4, fall: 1 });
        }
      }
    }
  }
}
