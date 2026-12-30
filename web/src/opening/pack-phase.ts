import * as THREE from 'three';
import { isCalm } from '../calm.ts';
import { Spring, ease, smooth } from '../easing.ts';
import { CARD_T } from '../gl/card.ts';
import type { Pack } from '../gl/pack.ts';
import { PACK_H, PACK_W } from '../gl/size.ts';
import { MouthLight } from '../gl/stage.ts';
import { PEEK, type ShelfPack } from '../home/shelf-pack.ts';
import type { Ui } from '../ui.ts';
import type { Hand } from './hand.ts';
import type { Phase } from './phase.ts';
import type { World } from './world.ts';

/** From the ball until the cards are in the player's hand. */
export class PackPhase implements Phase {
  readonly turnsFreely = false;

  private world: World;
  private ui: Ui;
  private onOpen: () => void;
  private hand?: Hand;
  /** The wrapper, if there is one: the ball leaves only the cards of a pack that was sealed. */
  private shelf?: ShelfPack;
  /** bare is only the cards, growing out of the ball's light. arriving is a torn pack, on its way to where its cards come out. */
  private state: 'away' | 'bare' | 'arriving' | 'emerging' | 'falling' = 'away';
  /** Seconds in this state. */
  private t = 0;
  /** Where the pack is, and how large, before it falls. */
  private place = { x: 0, y: 0, z: 0, s: 1 };
  private mouth = new MouthLight();

  private yaw = new Spring(0, 0, 8, 0.75);
  private pitch = new Spring(0, 0, 8, 0.75);
  private jolt = new Spring(0, 0, 26, 0.35);
  private pose = new THREE.Object3D();

  /** onOpen is called each time a pack's cards are out. */
  constructor(world: World, ui: Ui, onOpen: () => void) {
    this.world = world;
    this.ui = ui;
    this.onOpen = onOpen;
    this.mouth.mesh.position.set(0, PACK_H * 0.40 + 4.5, 0);
    this.mouth.u.uFrom.value = -PACK_W * 0.44;
    this.mouth.u.uTo.value = PACK_W * 0.5;
  }

  private get mesh(): Pack {
    if (!this.shelf) throw new Error('there is no wrapper');
    return this.shelf.pack;
  }

  /** Whether the cards are still in the pack. */
  get isClosed() {
    return this.state === 'arriving';
  }

  /** Takes over a pack from the ball. */
  present(shelf: ShelfPack, hand: Hand) {
    this.go('away');
    this.hand = hand;
    const { position, rotation, scale } = shelf.pack.group;
    this.place = { x: position.x, y: position.y, z: position.z, s: scale.z };
    if (!shelf.isTorn) {
      shelf.dispose();
      return this.go('bare');
    }
    this.shelf = shelf;
    shelf.order = 0;
    this.mesh.group.add(this.mouth.mesh);
    this.mouth.u.uK.value = 0;
    // From however it was held.
    this.yaw.set(rotation.y);
    this.yaw.to = 0;
    this.pitch.set(rotation.x);
    this.pitch.to = 0;
    this.go('arriving');
  }

  /** Lets go of the pack, wherever it is. */
  drop() {
    if (!this.shelf) return this.go('away');
    this.mesh.layered = this.shelf.showsCards;
    this.mouth.u.uK.value = 0;
    this.go('falling');
  }

  private go(state: PackPhase['state']) {
    this.state = state;
    this.t = 0;
    if (state !== 'away') return;
    this.mouth.mesh.removeFromParent();
    this.shelf?.dispose();
    this.shelf = undefined;
  }

  /** Also runs after the phase has ended, while the pack falls out of view. */
  step(dt: number) {
    if (this.state === 'away') return;
    this.t += dt;
    this.stepPlace(dt);
    if (this.state === 'bare') return this.stepBare(dt);
    const { group } = this.mesh;
    this.stepPose(dt);
    this.stepMouth(dt);
    if (this.state === 'arriving' && this.t > 0.55) this.takeOut();
    if (this.state === 'emerging') this.stepEmerging(dt);
    if (this.state === 'falling') {
      group.position.y -= (6 + this.t * 60) * dt;
      if (group.position.y < -20) this.go('away');
    }
  }

  /** Glides to where the cards come out. */
  private stepPlace(dt: number) {
    if (this.state === 'falling') return;
    const { place, shelf } = this, k = ease(this.state === 'arriving' ? 9 : 6, dt);
    place.x -= place.x * k;
    place.y += (0.35 - place.y) * k;
    place.z -= place.z * k;
    place.s += (1 - place.s) * k;
    shelf?.pack.group.position.set(place.x, place.y, place.z);
    shelf?.pack.group.scale.setScalar(place.s);
  }

  /** Only the backs of the cards show, and those are all alike, so they needn't have loaded yet. */
  private stepBare(dt: number) {
    const { hand } = this;
    if (!hand) return;
    this.placeCards(0, 1);
    hand.step(dt);
    if (this.t < 0.6) return;
    if (!hand.isLoaded) return this.ui.say('Loading cards');
    this.finish();
  }

  private finish() {
    this.ui.say('');
    this.go('away');
    this.onOpen();
  }

  /** The cards that are left come out of the torn pack. */
  private takeOut() {
    this.ui.say('');
    navigator.vibrate?.(14);
    this.go('emerging');
    if (isCalm()) return;
    this.jolt.v += 2.5;
    this.world.punch.v += 0.5;
    this.world.backdrop.flash = 0.2;
  }

  private stepPose(dt: number) {
    const { motion, time } = this.world;
    this.mesh.group.rotation.set(
      this.pitch.step(dt) - motion.x * 0.8 + Math.sin(time * 1.1) * 0.015,
      this.yaw.step(dt) + motion.y * 0.9 + Math.sin(time * 0.8) * 0.04,
      this.jolt.step(dt) * 0.12,
    );
  }

  /** Light spills out of the pack while the cards come out. */
  private stepMouth(dt: number) {
    const m = this.mouth.u, want = this.state === 'emerging' ? 0.95 * (1 - smooth(0.55, 1, this.t)) : 0;
    m.uTime.value = this.world.time;
    m.uK.value += (want - m.uK.value) * ease(12, dt);
    this.mouth.mesh.visible = m.uK.value > 0.01;
  }

  private stepEmerging(dt: number) {
    const loaded = !!this.hand?.isLoaded;
    if (!loaded && this.t > 0.55) {
      this.t = 0.55;
      this.ui.say('Loading cards');
    }
    const t = this.t, drop = Math.max(0, t - 0.62);
    this.mesh.group.position.y = this.place.y - drop * drop * 46;
    if (loaded) this.shelf?.hideCards();
    this.mesh.layered = t < 1.05;
    this.placeCards(THREE.MathUtils.lerp(PEEK, 3.4, smooth(0.3, 0.75, t)), smooth(0.75, 1.2, t));
    this.hand?.step(dt);
    if (t > 1.2) this.finish();
  }

  /** Poses the cards inside the wrapper, risen this far out of it. At settle 1 they float free. */
  private placeCards(rise: number, settle: number) {
    const { hand, pose, place, shelf } = this, free = 1 - settle, { lerp } = THREE.MathUtils;
    if (!hand) return;
    const r = pose.rotation;
    if (shelf) r.copy(shelf.pack.group.rotation);
    else r.set(0, 0, 0);
    hand.cards.forEach((c, i) => {
      if (i < hand.gone) return;
      // In a torn pack others stand in for them until they have loaded.
      c.group.visible = hand.isLoaded || !shelf;
      pose.position.set(0, -0.45 + rise, lerp((hand.last / 2 - i) * CARD_T * 0.5, -i * CARD_T * 1.25, settle)).applyEuler(r);
      c.flip.set(Math.PI);
      Object.assign(c.to, {
        x: pose.position.x * place.s * free + place.x, y: lerp(pose.position.y * place.s, 0, settle) + place.y, z: pose.position.z * place.s + place.z,
        rx: r.x * free, ry: r.y * free, rz: r.z * free, s: lerp(0.97, 1, settle) * place.s,
      });
      c.rate = 60;
      if (!shelf || this.t < 0.2) c.snap();
    });
  }
}
