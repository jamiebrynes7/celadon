import * as THREE from 'three';

/** Loads images off the main thread and hands them to the GPU one per frame. */
export class Textures {
  private gl: THREE.WebGLRenderer;
  private loader = new THREE.ImageBitmapLoader();
  private uploads: { texture: THREE.Texture; done: () => void }[] = [];

  constructor(gl: THREE.WebGLRenderer) {
    this.gl = gl;
    this.loader.setOptions({ imageOrientation: 'flipY' });
  }

  /** Resolves to undefined if there is no image, or it doesn't load. */
  async load(url: string | undefined, content: 'colour' | 'data' = 'colour'): Promise<THREE.Texture | undefined> {
    if (!url) return undefined;
    let image: ImageBitmap;
    try {
      image = await this.loader.loadAsync(url);
    } catch (error) {
      console.warn(`loading ${url} failed`, error);
      return undefined;
    }
    const texture = new THREE.Texture(image);
    texture.flipY = false;
    texture.colorSpace = content === 'colour' ? THREE.SRGBColorSpace : THREE.NoColorSpace;
    texture.anisotropy = 4;
    texture.needsUpdate = true;
    // Three.js frees only the GPU's copy. Closed any earlier, a lost WebGL context couldn't be restored.
    texture.addEventListener('dispose', () => image.close());
    return texture;
  }

  /** Uploading eleven textures at once drops frames, so each waits for a frame of its own. */
  upload(texture: THREE.Texture) {
    return new Promise<void>((done) => this.uploads.push({ texture, done }));
  }

  uploadNext() {
    const next = this.uploads.shift();
    if (!next) return;
    this.gl.initTexture(next.texture);
    next.done();
  }
}
