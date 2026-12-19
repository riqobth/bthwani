import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
import { fileURLToPath } from 'node:url';

// Workspace packages are outside Vite's application root. Watch their source
// directories so edits invalidate the same modules served to the browser.
const workspaceSources = ['api-client', 'design-tokens', 'brand'].map(name =>
  fileURLToPath(new URL(`../../packages/${name}/src`, import.meta.url))
);

export default defineConfig({
  plugins: [
    react(),
    {
      name: 'watch-workspace-sources',
      configureServer(server) {
        server.watcher.add(workspaceSources);
      },
    },
  ],
  base: '/',
  server: {
    host: '127.0.0.1',
    port: 61103,
    strictPort: true,
    fs: {
      allow: ['../..'],
    },
  },
  build: {
    outDir: 'dist',
    emptyOutDir: true,
  },
});
