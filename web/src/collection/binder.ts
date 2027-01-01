import * as THREE from 'three';
import { RoundedBoxGeometry } from 'three/examples/jsm/geometries/RoundedBoxGeometry.js';
import { ease, smooth } from '../easing.ts';
import { drawArrow, drawGrain, drawLining } from './cover-art.ts';
import { BELOW, BOARD, COVER_H, COVER_W, GUTTER, PAGE_H, PAGE_W, SPINE, SPINE_OPEN, STRIP } from './layout.ts';
import { HOLES } from './page-art.ts';

const board = new RoundedBoxGeometry(COVER_W, COVER_H, BOARD, 2, 0.2).translate(COVER_W / 2, 0, 0);
/** As wide as 1, because a spine gets narrower while the binder opens. */
const back = new RoundedBoxGeometry(1, COVER_H, BOARD, 2, 0.2).translate(0.5, 0, 0);
const face = new THREE.PlaneGeometry(1, 1);
const grip = new THREE.TorusGeometry(0.92, 0.17, 10, 36), hole = new THREE.CircleGeometry(0.92, 32);
const ring = new THREE.TorusGeometry(1, 0.13, 10, 40, Math.PI).rotateX(Math.PI / 2);
const chrome = new THREE.MeshStandardMaterial({ color: 0xdfe6ea, metalness: 1, roughness: 0.22 });
const dark = new THREE.MeshBasicMaterial({ color: 0x030506 });
const paper = new THREE.MeshStandardMaterial({ color: 0x1b222b, roughness: 0.5 });
const grain = drawGrain();
const arrowMark = drawArrow();
const lining = new THREE.MeshStandardMaterial({ map: drawLining(), transparent: true, roughness: 0.7 });

/** An arrow in the cover that turns a page. It's faint if there is no page to turn to. */
class Arrow {
  readonly mesh = new THREE.Mesh(face, new THREE.MeshStandardMaterial({ map: arrowMark, transparent: true, opacity: 0, roughness: 0.5 }));
  private strength = 0;

  constructor(toRight: boolean) {
    // Turned around its own height, so that the light edge stays below.
    this.mesh.scale.set(toRight ? 1.5 : -1.5, 1.5, 1);
  }

  /** shown is how much of it is there. */
  step(dt: number, shown: number, isOn: boolean) {
    this.strength += ((isOn ? 1 : 0.3) - this.strength) * ease(8, dt);
    this.mesh.visible = shown > 0;
    this.mesh.material.opacity = shown * this.strength;
  }

  dispose() {
    this.mesh.material.dispose();
  }
}

/**
 * A ring binder. Its back cover lies still, and the spine and the front cover
 * turn around their hinges, each by a quarter. The origin is between the rings,
 * at the depth of the pages.
 */
export class Binder {
  readonly group = new THREE.Group();
  /** What hangs on the rings. */
  readonly sheets = new THREE.Group();
  /** From 0, closed, to 1, flat open. */
  opened = 0;
  private spine = new THREE.Group();
  private front = new THREE.Group();
  private plate: THREE.Mesh;
  private label: THREE.Mesh<THREE.PlaneGeometry, THREE.MeshStandardMaterial>;
  private cover: THREE.Mesh<THREE.PlaneGeometry, THREE.MeshStandardMaterial>;
  private vinyl: THREE.MeshStandardMaterial;
  private rings = new THREE.Group();
  private arrows = [new Arrow(false), new Arrow(true)];
  /** The edges of the pages, while they are pressed together. */
  private block = new THREE.Mesh(new THREE.BoxGeometry(PAGE_W, PAGE_H, SPINE * 0.62), paper);

  constructor(colour: THREE.ColorRepresentation) {
    this.vinyl = new THREE.MeshStandardMaterial({ color: colour, roughness: 0.46, bumpMap: grain, bumpScale: 0.5 });
    const { group, spine, front, vinyl, rings } = this;
    const bottom = new THREE.Mesh(board, vinyl);
    bottom.position.x = SPINE / 2;
    const lid = new THREE.Mesh(board, vinyl);
    const print = () => new THREE.MeshStandardMaterial({ transparent: true, roughness: 0.36 });
    this.cover = new THREE.Mesh(face, print());
    this.cover.scale.set(COVER_W, COVER_H, 1);
    // The outside of the front cover looks away from the pages. It is held off the board by a distance, because polygonOffset
    // has no limit at the steep angle of a closed binder, and would draw it through everything in front.
    this.cover.position.set(COVER_W / 2, 0, BOARD / 2 + 0.02);
    this.cover.visible = false;
    const inside = new THREE.Mesh(face, lining);
    inside.scale.set(COVER_W, COVER_H, 1);
    inside.position.set(COVER_W / 2, 0, -BOARD / 2 - 0.02);
    inside.rotation.y = Math.PI;
    front.add(lid, this.cover, inside);

    this.plate = new THREE.Mesh(back, vinyl);
    this.label = new THREE.Mesh(face, print());
    const rim = new THREE.Mesh(grip, chrome), finger = new THREE.Mesh(hole, dark);
    for (const part of [rim, finger]) {
      part.position.set(SPINE / 2, -COVER_H * 0.375, BOARD / 2 + 0.03);
    }
    spine.add(this.plate, this.label, finger, rim, front);

    for (const y of HOLES) {
      const wire = new THREE.Mesh(ring, chrome);
      wire.position.y = y;
      rings.add(wire);
    }
    rings.scale.set(GUTTER + STRIP / 2, 1, GUTTER + STRIP / 2);
    this.sheets.add(rings, this.block);
    this.block.position.x = GUTTER + PAGE_W / 2;
    group.add(bottom, spine, this.sheets, ...this.arrows.map((arrow) => arrow.mesh));
    this.set(0);
  }

  setColour(colour: THREE.ColorRepresentation) {
    this.vinyl.color.set(colour);
  }

  setSpine(map: THREE.Texture) {
    this.label.material.map?.dispose();
    this.label.material.map = map;
    this.label.material.needsUpdate = true;
  }

  setCover(map: THREE.Texture) {
    this.cover.material.map?.dispose();
    this.cover.visible = true;
    this.cover.material.map = map;
    this.cover.material.needsUpdate = true;
  }

  /** at has the places of both arrows, and isOn whether there is a page to go back and on to. */
  stepArrows(dt: number, at: { x: number; y: number }[], isOn: boolean[]) {
    // They lie on both covers, so they are only there once those lie flat.
    this.arrows.forEach((arrow, i) => {
      arrow.mesh.position.set(at[i].x, at[i].y, 0.04 - BELOW);
      arrow.step(dt, smooth(0.93, 1, this.opened), isOn[i]);
    });
  }

  /** The angle of the front cover, which is 0 while it's closed and π once it lies open. */
  get angle() {
    return -(this.spine.rotation.y + this.front.rotation.y);
  }

  set(opened: number) {
    this.opened = opened;
    // The front cover starts, and the spine follows it down.
    const lid = smooth(0, 0.8, opened), fall = smooth(0.25, 1, opened);
    const wide = SPINE + (SPINE_OPEN - SPINE) * smooth(0.1, 0.8, opened);
    const { spine, front, plate, label, sheets, block } = this, bottom = this.group.children[0];
    bottom.position.set(wide / 2, 0, -BELOW - BOARD / 2);
    spine.position.set(wide / 2, 0, -BELOW - BOARD / 2);
    // It stands up from its hinge, and lies to the left of it in the end.
    spine.rotation.y = -Math.PI / 2 - (fall * Math.PI) / 2;
    plate.scale.x = wide;
    label.scale.set(wide, COVER_H, 1);
    label.position.set(wide / 2, 0, BOARD / 2 + 0.02);
    front.position.x = wide;
    front.rotation.y = Math.PI / 2 - (lid * Math.PI) / 2;
    // The rings are on the spine, so the pages move aside as that lies down.
    sheets.position.x = (SPINE / 2 + 0.9) * (1 - smooth(0.05, 0.75, opened));
    block.visible = opened < 0.3;
    block.position.z = SPINE * 0.31 - 0.4;
    this.rings.visible = opened > 0;
    if (!opened) for (const { mesh } of this.arrows) mesh.visible = false;
  }

  dispose() {
    this.group.removeFromParent();
    for (const { material } of [this.label, this.cover]) {
      material.map?.dispose();
      material.dispose();
    }
    for (const arrow of this.arrows) arrow.dispose();
    this.vinyl.dispose();
    this.block.geometry.dispose();
  }
}
