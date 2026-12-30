import { defineConfig } from 'vite';
import { buildOf } from './src/updates.ts';

const server = process.env.CELADON_URL ?? 'http://localhost:8080';

export default defineConfig({
  // Three.js alone is over Vite's default warning limit.
  build: { target: 'es2022', chunkSizeWarningLimit: 700 },
  plugins: [{
    name: 'has-build',
    // Otherwise an open page would never notice a new version, and nobody would notice that.
    transformIndexHtml: { order: 'post', handler: (html, { bundle }) => { if (bundle && !buildOf(html)) throw new Error('src/updates.ts doesn’t recognise the built page'); } },
  }],
  // `npm run dev` takes packs and images from a running Go server.
  server: { proxy: { '/api': server, '/images': server, '/masks': server } },
});
