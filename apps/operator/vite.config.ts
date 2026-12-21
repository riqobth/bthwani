import { defineConfig } from 'vite';
import react, { reactCompilerPreset } from '@vitejs/plugin-react';
import babel from '@rolldown/plugin-babel';
import { fileURLToPath } from 'node:url';
import { createHash } from 'node:crypto';

// Workspace packages are outside Vite's application root. Watch their source
// directories so edits invalidate the same modules served to the browser.
const workspaceSources = ['api-client', 'design-tokens', 'brand'].map(name =>
  fileURLToPath(new URL(`../../packages/${name}/src`, import.meta.url))
);

export default defineConfig({
  plugins: [
    react(),
    babel({ presets: [reactCompilerPreset()] }),
    {
      // Rolldown emits its internal runtime without original-source mappings.
      // The coverage collector may omit only a proven generated-only chunk,
      // not arbitrary bundles whose maps happen to be missing.
      name: 'record-unmapped-generated-runtime',
      apply: 'build',
      enforce: 'post',
      generateBundle(options, bundle) {
        if (!options.sourcemap) return;
        const runtime: Record<string, string> = {};
        for (const chunk of Object.values(bundle)) {
          if (chunk.type === 'chunk' && !chunk.map &&
              chunk.moduleIds.length === 1 && chunk.moduleIds[0] === '\0rolldown/runtime.js') {
            runtime[chunk.fileName] = createHash('sha256').update(chunk.code).digest('hex');
          }
        }
        this.emitFile({ type: 'asset', fileName: 'coverage-generated-runtime.json', source: JSON.stringify(runtime) });
      },
    },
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
