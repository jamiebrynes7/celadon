import * as THREE from 'three';
import { Spring } from '../easing.ts';
import { FONT } from '../font.ts';
import type { Condition } from './coming.ts';

const W = 5.7, H = 7.6, K = 90;
/** From the top of the card to the hole that it hangs by. */
const HOLE = 0.62;
const COLOURS = [['#d8473b', '#e8695a'], ['#e0a526', '#f0c04e'], ['#2f7fb4', '#4f9fd0'], ['#7a55a8', '#9674c2']];

const front = new THREE.PlaneGeometry(W, H).translate(0, HOLE - H / 2, 0);
const back = new THREE.PlaneGeometry(W, H).rotateY(Math.PI).translate(0, HOLE - H / 2, -0.03);
const cardboard = (map: THREE.Texture) => new THREE.MeshBasicMaterial({ map, alphaTest: 0.5, alphaToCoverage: true });
/** The few fronts there are, each drawn once. */
const fronts = new Map<string, THREE.MeshBasicMaterial>();

function frontOf(i: number) {
  const [colour, ray] = COLOURS[i % COLOURS.length];
  let material = fronts.get(colour);
  if (!material) fronts.set(colour, material = cardboard(drawFront(colour, ray)));
  return material;
}

/** A cardboard sign on the peg of a set that is still to come. Its back says what opens the set. */
export class Hanger {
  readonly group = new THREE.Group();
  private spin = new Spring(0, 0, 5, 0.42);
  private condition: Condition;
  /** Only there once it was turned over. Until then nobody sees it. */
  private back?: THREE.Mesh<THREE.PlaneGeometry, THREE.MeshBasicMaterial>;

  /** i counts the sets from the second one, and gives it its colour. */
  constructor(i: number, condition: Condition) {
    this.condition = condition;
    this.group.add(new THREE.Mesh(front, frontOf(i)));
  }

  get showsBack() {
    return Math.round(this.spin.to / Math.PI) % 2 !== 0;
  }

  /** Turns it to its other side. */
  turn(dir: 1 | -1) {
    if (!this.back) this.drawBack();
    this.spin.to += dir * Math.PI;
  }

  update(condition: Condition) {
    if (JSON.stringify(condition) === JSON.stringify(this.condition)) return;
    this.condition = condition;
    if (this.back) this.drawBack();
  }

  private drawBack() {
    this.dropBack();
    this.back = new THREE.Mesh(back, cardboard(drawBack(this.condition)));
    this.group.add(this.back);
  }

  private dropBack() {
    this.back?.material.map?.dispose();
    this.back?.material.dispose();
    this.back?.removeFromParent();
  }

  dispose() {
    this.dropBack();
    this.group.removeFromParent();
  }

  step(dt: number, swing: number) {
    this.group.rotation.set(0, this.spin.step(dt), swing * 1.5);
  }
}

function draw(paint: (c: CanvasRenderingContext2D, w: number, h: number) => void) {
  const canvas = document.createElement('canvas'), w = canvas.width = W * K, h = canvas.height = H * K, c = canvas.getContext('2d')!;
  c.beginPath();
  c.roundRect(2, 2, w - 4, h - 4, 40);
  c.arc(w / 2, HOLE * K, 21, 0, Math.PI * 2, true);
  c.clip();
  paint(c, w, h);
  const texture = new THREE.CanvasTexture(canvas);
  texture.colorSpace = THREE.SRGBColorSpace;
  texture.anisotropy = 8;
  return texture;
}

/** Bare cardboard, with the condition printed on it in one colour. */
const drawBack = ({ before, progress }: Condition) => draw((c, w, h) => {
  const x = w / 2;
  c.fillStyle = '#c3a67d';
  c.fillRect(0, 0, w, h);
  c.fillStyle = '#b7996f';
  for (let y = 0; y < h; y += 14) c.fillRect(0, y, w, 3);
  c.fillStyle = c.strokeStyle = '#43301c';
  c.textAlign = 'center';
  // The heaviest weight makes a 0 look like a disc.
  const say = (text: string, y: number, size: number, weight = 700) => {
    c.font = `${weight} ${size}px ${FONT}`;
    c.fillText(text, x, y, w - 70);
  };
  if (!progress) {
    say('after', h * 0.47, 58, 500);
    say(before, h * 0.6, 78);
    return;
  }
  say(before, h * 0.36, 78);
  // The marks that these cards have for their rarity: a circle on commons and a diamond on uncommons.
  const y = h * 0.47;
  c.beginPath();
  c.arc(x - 30, y, 17, 0, Math.PI * 2);
  c.fill();
  c.beginPath();
  c.moveTo(x + 30, y - 23);
  c.lineTo(x + 53, y);
  c.lineTo(x + 30, y + 23);
  c.lineTo(x + 7, y);
  c.fill();
  say(`${progress.seen} of ${progress.needed}`, h * 0.68, 124);
});

const drawFront = (colour: string, ray: string) => draw((c, w, h) => {
  const x = w / 2, y = h * 0.44, r = w * 0.27;
  c.fillStyle = '#fbf6e6';
  c.fillRect(0, 0, w, h);
  c.save();
  c.beginPath();
  c.roundRect(20, 20, w - 40, h - 40, 26);
  c.clip();
  c.fillStyle = colour;
  c.fillRect(0, 0, w, h);
  c.fillStyle = ray;
  for (let i = 0; i < 12; i++) {
    c.beginPath();
    c.moveTo(x, y);
    c.arc(x, y, h, (i * Math.PI) / 6, ((i + 0.5) * Math.PI) / 6);
    c.fill();
  }
  c.restore();
  sleepingBall(c, x, y, r);
  c.textAlign = 'center';
  c.fillStyle = '#fbf6e6';
  c.strokeStyle = '#1b2a33';
  c.lineJoin = 'round';
  const say = (text: string, dy: number, size: number, turn: number) => {
    c.save();
    c.translate(x, h * dy);
    c.rotate(turn);
    c.font = `800 ${size}px ${FONT}`;
    c.lineWidth = size * 0.2;
    c.strokeText(text, 0, 0, w - 70);
    c.fillText(text, 0, 0, w - 70);
    c.restore();
  };
  say('Coming', 0.79, 112, -0.05);
  say('soon!', 0.925, 112, -0.05);
});

/** A Poké Ball that has nodded off while it waits. */
function sleepingBall(c: CanvasRenderingContext2D, x: number, y: number, r: number) {
  const ink = '#1b2a33';
  c.save();
  c.translate(x, y);
  c.rotate(-0.16);
  c.lineWidth = 11;
  c.strokeStyle = c.fillStyle = ink;
  c.beginPath();
  c.arc(0, 0, r, 0, Math.PI * 2);
  c.fillStyle = '#fdfdfb';
  c.fill();
  c.beginPath();
  c.arc(0, 0, r, Math.PI, 0);
  c.closePath();
  c.fillStyle = '#e4473c';
  c.fill();
  c.beginPath();
  c.arc(0, 0, r, 0, Math.PI * 2);
  c.moveTo(-r, 0);
  c.lineTo(r, 0);
  c.stroke();
  c.beginPath();
  c.arc(0, 0, r * 0.2, 0, Math.PI * 2);
  c.fillStyle = '#fdfdfb';
  c.fill();
  c.stroke();
  // Closed eyes and a small smile.
  c.lineWidth = 9;
  c.lineCap = 'round';
  for (const [ex, from, to, size] of [[-r * 0.48, 0.15, 0.85, 0.17], [r * 0.48, 0.15, 0.85, 0.17], [0, 0.2, 0.8, 0.14]] as const) {
    c.beginPath();
    c.arc(ex, ex ? r * 0.26 : r * 0.42, r * size, from * Math.PI, to * Math.PI);
    c.stroke();
  }
  c.restore();
  c.fillStyle = '#fbf6e6';
  c.strokeStyle = ink;
  c.lineWidth = 9;
  c.lineJoin = 'round';
  for (const [dx, dy, size] of [[0.82, -0.72, 56], [1.12, -1.02, 74]] as const) {
    c.font = `800 ${size}px ${FONT}`;
    c.strokeText('z', x + r * dx, y + r * dy);
    c.fillText('z', x + r * dx, y + r * dy);
  }
}
