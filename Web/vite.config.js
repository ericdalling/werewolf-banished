import { defineConfig } from 'vite'

export default defineConfig({
  build: {
    rollupOptions: {
      output: {
        entryFileNames: 'assets/controller.js',
        assetFileNames: 'assets/controller[extname]',
      },
    },
  },
})
