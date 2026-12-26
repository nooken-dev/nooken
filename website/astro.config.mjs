import { defineConfig } from 'astro/config'
import tailwindcss from '@tailwindcss/vite'
import { loadEnv } from 'vite'

const env = loadEnv(process.env.NODE_ENV ?? 'production', process.cwd(), 'PUBLIC_')
const base = (env.PUBLIC_SITE_BASE || '').replace(/^\/+|\/+$/g, '')

export default defineConfig({
  output: 'static',
  base: base ? `/${base}/` : '/',
  trailingSlash: 'always',
  devToolbar: { enabled: false },
  vite: {
    plugins: [tailwindcss()],
    server: { fs: { allow: ['.', '../game/assets/art/landside-mark.png', '../game/assets/badges', '../game/ui/settings/window_preview.gd'] } },
  },
})
