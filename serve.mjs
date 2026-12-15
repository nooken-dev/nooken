import { createServer } from 'node:http'
import { readFile } from 'node:fs/promises'

const port = Number(process.env.PORT || 4173)
const entry = new URL('./GameOS.html', import.meta.url)
const server = createServer(async (req, res) => {
  if (
    !['GET', 'HEAD'].includes(req.method) ||
    !['127.0.0.1:' + port, 'localhost:' + port].includes(req.headers.host)
  ) {
    res.writeHead(403)
    res.end()
    return
  }
  const route = req.url.split('?')[0]
  if (route === '/favicon.ico') {
    res.writeHead(204)
    res.end()
    return
  }
  if (!['/', '/index.html', '/GameOS.html'].includes(route)) {
    res.writeHead(404)
    res.end('Not found')
    return
  }
  try {
    const html = await readFile(entry)
    res.writeHead(200, {
      'Content-Type': 'text/html; charset=utf-8',
      'Cache-Control': 'no-cache',
      'Content-Length': html.length,
      'X-Content-Type-Options': 'nosniff',
      'X-Frame-Options': 'DENY',
      'Referrer-Policy': 'no-referrer',
    })
    res.end(req.method === 'GET' ? html : undefined)
  } catch {
    res.writeHead(503)
    res.end('Run npm run build to prepare the game.')
  }
})
server.listen(port, '127.0.0.1', () => console.log('Mossfall is running at http://127.0.0.1:' + port + '/'))
