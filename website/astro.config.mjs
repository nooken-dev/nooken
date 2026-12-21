import { defineConfig } from 'astro/config'
import tailwindcss from '@tailwindcss/vite'
import { loadEnv } from 'vite'

const env = loadEnv(process.env.NODE_ENV ?? 'production', process.cwd(), 'PUBLIC_')
const base = (env.PUBLIC_SITE_BASE || '').replace(/^\/+|\/+$/g, '')

export default defineConfig({
  output: 'static',
  base: base ? `/${base}/` : '/',
  trailingSlash: 'always',
  vite: { plugins: [tailwindcss()] },
})
