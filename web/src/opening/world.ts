import * as THREE from 'three';
import { CELADON, typeColour } from '../colours.ts';
import { Spring } from '../easing.ts';
import { light, type Card } from '../gl/card.ts';
import { Backdrop, Burst, Sparks } from '../gl/stage.ts';
import { studio } from '../gl/studio.ts';
import { Textures } from '../gl/textures.ts';
import { Motion } from '../motion.ts';
import { browserNotes } from '../notes.ts';
import { Tilt } from '../tilt.ts';

// The backdrop, sparks and burst write display values directly, so their
// colours must not be converted to linear.
const display = (hex: string) => new THREE.Color().setStyle(hex, THREE.LinearSRGBColorSpace);

export const NEUTRAL = display(CELADON);
export const GOLD = new THREE.Color(1, 0.8, 0.42);
export const typeLight = (type: string) => display(typeColour(type));
export const wrapperLight = display;

/** Everything on screen besides the pack and its cards, and how the player is looking at it. */
export class World {
  readonly gl: THREE.WebGLRenderer;
  readonly scene = new THREE.Scene();
  readonly camera = new THREE.PerspectiveCamera(28, 1, 1, 120);
  readonly motion = new Motion();
  readonly tilt = new Tilt({ motion: this.motion, isTouch: matchMedia('(any-pointer: coarse)').matches, notes: browserNotes() });
  readonly textures: Textures;

  readonly backdrop = new Backdrop();
  readonly sparks = new Sparks();
  readonly burst = new Burst();

  /** Kicks of the camera, forwards and sideways. */
  readonly punch = new Spring(0, 0, 11, 0.55);
  readonly shake = new Spring(0, 0, 38, 0.18);
  /** How far a drag or the mouse has turned things. */
  readonly tiltX = new Spring(0, 0, 13, 0.75);
  readonly tiltY = new Spring(0, 0, 13, 0.75);
  /** That and the phone's motion together, as of this frame. */
  readonly lean = { x: 0, y: 0 };

  time = 0;
  /** What the camera sees at the cards' distance, in world units, and pixels per unit. */
  view = { w: 10, h: 15, px: 50 };

  private sweep = 0;
  private distance = 30;
  private ray = new THREE.Raycaster();
  private plane = new THREE.Plane(new THREE.Vector3(0, 0, 1), 0);

  /** Throws if the browser has no WebGL. */
  constructor(canvas: HTMLCanvasElement) {
    this.gl = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: false, powerPreference: 'high-performance' });
    this.textures = new Textures(this.gl);
    this.scene.environment = studio(this.gl);
    // Three.js restores what came from an image. The reflections were drawn, so they are drawn again.
    canvas.addEventListener('webglcontextrestored', () => { this.scene.environment = studio(this.gl); });
    // Behind the packs of every order.
    const behind = new THREE.Group();
    behind.renderOrder = -100;
    behind.add(this.backdrop.mesh);
    this.scene.add(behind, this.sparks.points, this.burst.mesh);
    addEventListener('resize', () => this.resize());
    this.resize();
  }

  private resize() {
    const w = innerWidth, h = innerHeight;
    // More than 2 pixels per point costs frames and can't be seen.
    this.gl.setPixelRatio(Math.min(devicePixelRatio, 2));
    this.gl.setSize(w, h, false);
    this.camera.aspect = w / h;
    const t = Math.tan((this.camera.fov * Math.PI) / 360);
    const distance = Math.max(15.6 / 2 / t, 8.9 / 2 / t / this.camera.aspect);
    this.distance = distance;
    this.camera.position.set(0, 0.2, distance);
    this.camera.updateProjectionMatrix();
    this.sparks.resize((h * this.gl.getPixelRatio()) / (2 * t));
    this.view = { h: 2 * distance * t, w: 2 * distance * t * this.camera.aspect, px: h / (2 * distance * t) };
  }

  private aim(x: number, y: number) {
    this.ray.setFromCamera(new THREE.Vector2((x / innerWidth) * 2 - 1, 1 - (y / innerHeight) * 2), this.camera);
  }

  /** The point at the cards' distance under a point of the screen. */
  at(x: number, y: number) {
    this.aim(x, y);
    const hit = new THREE.Vector3();
    this.ray.ray.intersectPlane(this.plane, hit);
    return hit;
  }

  /** The index of the card under a point of the screen, or -1. */
  cardAt(x: number, y: number, cards: Card[]) {
    this.aim(x, y);
    const hit = this.ray.intersectObjects(cards.map((c) => c.group), true)[0];
    return hit ? cards.findIndex((c) => c.group === hit.object.parent) : -1;
  }

  /** Sends light across the cards. */
  sweepLight(strength: number) {
    this.sweep = Math.max(this.sweep, strength);
  }

  /** Puts out whatever an earlier pack left glowing. */
  calm() {
    this.burst.mesh.visible = false;
    this.backdrop.dark = 0;
  }

  /** Runs before the phase. envTilt is how much a tilt turns the reflections too. */
  begin(dt: number, envTilt: number) {
    const { motion, lean } = this;
    this.time += dt;
    motion.step(dt);
    lean.x = this.tiltX.step(dt) + motion.x;
    lean.y = this.tiltY.step(dt) + motion.y;
    this.sweep *= Math.exp(-2.6 * dt);
    light.uLight.value.set(motion.y * 0.7 - this.sweep * 0.55, -motion.x * 0.7 + this.sweep * 0.4);
    this.scene.environmentRotation.set(motion.x * 0.8, motion.y * 1.1 + lean.y * envTilt, 0);
    this.textures.uploadNext();
  }

  /** Runs after the phase, and draws. */
  finish(dt: number) {
    this.sparks.step(dt, this.time, this.backdrop.tint);
    this.backdrop.step(dt, this.time, this.camera.aspect, this.lean.y, this.lean.x);
    const shake = this.shake.step(dt);
    this.camera.position.set(shake * 0.18, 0.2 + shake * 0.11, this.distance * (1 - this.punch.step(dt)));
    this.gl.render(this.scene, this.camera);
  }

  /** Lets go of a tilt. */
  release() {
    this.tiltX.to = 0;
    this.tiltY.to = 0;
    // After a full turn, unwind the short way.
    this.tiltY.x -= Math.round(this.tiltY.x / (Math.PI * 2)) * Math.PI * 2;
  }
}

