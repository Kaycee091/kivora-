import { fileURLToPath } from 'node:url';
import { defineConfig } from 'vitest/config';

// Same "@/..." import shortcut as tsconfig.json, so route handlers can be tested.
export default defineConfig({
  resolve: {
    alias: { '@': fileURLToPath(new URL('./src', import.meta.url)) },
  },
});
