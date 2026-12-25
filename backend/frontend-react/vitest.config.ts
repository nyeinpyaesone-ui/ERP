import { defineConfig } from 'vitest/config'
import react from '@vitejs/plugin-react'

export default defineConfig({
  plugins: [react()],
  test: {
    environment: 'jsdom',
    setupFiles: ['./src/test/setup.ts'],
    include: ['src/**/*.{test,spec}.{js,jsx,ts,tsx}'],
    // GitHub Actions runners should not boot many jsdom workers at once.
    // Run test files sequentially; Vitest 4 removed the old poolOptions block.
    fileParallelism: false,
  },
})
