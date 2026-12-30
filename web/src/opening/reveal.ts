import type { Color } from 'three';
import { isHolo, type CardInfo } from '../api.ts';
import { ease, smooth } from '../easing.ts';
import type { Card } from '../gl/card.ts';
import type { Ui } from '../ui.ts';
import { GOLD, typeLight, type World } from './world.ts';

/** The last card: it shivers for a moment, then spins round. Only a holo gets the full show. */
export class Reveal {
  private world: World;
  private ui: Ui;
  private card: Card;
  private name: string;
  private colour: Color;
  private isHolo: boolean;
  private state: 'waiting' | 'charging' | 'shown' = 'waiting';
  private charge = 0;
  private onShown: () => void;
  private settledAt = Infinity;

  constructor(world: World, ui: Ui, card: Card, info: CardInfo, onShown: () => void) {
    this.world = world;
    this.ui = ui;
    this.card = card;
    this.name = info.name;
    this.colour = typeLight(info.type);
    this.isHolo = isHolo(info);
    this.onShown = onShown;
    const { burst, backdrop } = world;
    burst.mesh.visible = true;
    burst.u.uT.value = -1;
    burst.u.uCharge.value = 0;
    burst.u.uC.value.copy(GOLD);
    backdrop.dark = 0.45;
  }

  get isShown() {
    return this.state === 'shown';
  }

  /** False while the card still spins, so that an impatient tap doesn't skip past it. */
  get isSettled() {
    return this.world.time > this.settledAt;
  }

  begin() {
    if (this.state !== 'waiting') return;
    this.state = 'charging';
    this.ui.say('');
    this.world.backdrop.dark = 1;
    navigator.vibrate?.([8, 60, 8, 45, 10, 30, 12]);
  }

  /** Runs after the card has moved, because the shiver is on top of that. */
  step(dt: number) {
    const { u } = this.world.burst;
    u.uTime.value = this.world.time;
    if (this.state === 'waiting') u.uCharge.value = 0.12 + 0.1 * Math.sin(this.world.time * 2.6);
    else if (this.state === 'charging') this.stepCharge(dt);
    else {
      u.uT.value += dt;
      u.uCharge.value *= Math.exp(-3 * dt);
      u.uC.value.lerp(this.colour, ease(3, dt));
    }
  }

  private stepCharge(dt: number) {
    const { burst, sparks, time } = this.world, { group } = this.card;
    this.charge += dt / 0.62;
    burst.u.uCharge.value = smooth(0, 1, this.charge);
    group.rotation.z += Math.sin(time * 74) * 0.022 * this.charge;
    group.scale.setScalar(1 - 0.07 * smooth(0, 1, this.charge));
    if (Math.random() < 0.8) sparks.emit(2, () => { const a = Math.random() * 6.283; return [Math.cos(a) * 7.5, 0.35 + Math.sin(a) * 8, 0]; }, () => [0, 0, 0], GOLD, { size: 0.5, span: 0.5, drag: 0, fall: 0 });
    if (this.charge >= 1) this.turnOver();
  }

  private turnOver() {
    const { backdrop, burst, punch, shake, sparks, time } = this.world, { flip } = this.card, { colour } = this, big = this.isHolo;
    this.state = 'shown';
    this.onShown();
    this.settledAt = time + (big ? 1.2 : 0.7);

    // An odd number of half turns looks the same at rest, so extra spin can be added freely.
    flip.x = Math.PI * (big ? 3 : 1);
    flip.freq = big ? 6.4 : 8.5;
    flip.damp = big ? 0.74 : 0.62;
    flip.to = 0;
    this.world.sweepLight(big ? 2 : 0.8);
    backdrop.dark = big ? 0.35 : 0;
    backdrop.tint.copy(colour);
    backdrop.flash = big ? 1 : 0.25;
    burst.u.uT.value = 0;
    burst.u.uK.value = big ? 1 : 0.22;
    punch.v += big ? 2.4 : 0.7;
    if (big) shake.v += 12;
    navigator.vibrate?.(big ? [30, 40, 60] : 14);
    sparks.emit(big ? 150 : 24, () => { const a = Math.random() * 6.283; return [Math.cos(a) * 3, 0.35 + Math.sin(a) * 4.2, -0.5]; },
      () => { const a = Math.random() * 6.283, k = 5 + Math.random() * 20; return [Math.cos(a) * k, Math.sin(a) * k, Math.random() * 8]; },
      big ? GOLD.clone().lerp(colour, 0.45) : colour, { size: 0.95, span: 1.7, drag: 2.6, fall: 3.5 });
    this.ui.title(this.name);
    this.ui.say('Drag to turn it. Tap when you are done');
  }
}
