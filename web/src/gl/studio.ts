import * as THREE from 'three';

/** A dark studio with a few softboxes, for the foil to reflect. */
export function studio(gl: THREE.WebGLRenderer) {
  const scene = new THREE.Scene();
  scene.add(new THREE.Mesh(new THREE.SphereGeometry(20, 24, 12), new THREE.MeshBasicMaterial({ color: 0x3d4a4c, side: THREE.BackSide })));
  const softbox = (x: number, y: number, z: number, w: number, h: number, colour: number, strength: number) => {
    const m = new THREE.Mesh(new THREE.PlaneGeometry(w, h), new THREE.MeshBasicMaterial({ color: new THREE.Color(colour).multiplyScalar(strength), side: THREE.DoubleSide }));
    m.position.set(x, y, z);
    m.lookAt(0, 0, 0);
    scene.add(m);
  };
  softbox(-7, 9, 11, 4, 13, 0xffffff, 7);
  softbox(9, 4, 10, 2.2, 14, 0xe9f4ff, 6);
  softbox(0, 15, 3, 14, 5, 0xfff2df, 5);
  softbox(2, -12, 8, 12, 3, 0xbfe6d8, 2.2);
  softbox(-14, 0, -4, 5, 12, 0xffffff, 3);
  softbox(14, 0, -4, 5, 12, 0xffffff, 3);

  const generator = new THREE.PMREMGenerator(gl);
  const environment = generator.fromScene(scene, 0.02).texture;
  generator.dispose();
  return environment;
}
