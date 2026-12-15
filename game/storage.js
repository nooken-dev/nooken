import { initial } from './space.js'

// The content and spatial address change in one IndexedDB transaction. Only
// records actually touched by the edit are written. No filename is a key.
export async function openSpace() {
  const db = await new Promise((resolve, reject) => {
    const req = indexedDB.open('gameos-mossfall', 1)
    req.onupgradeneeded = () => {
      const store = req.result.createObjectStore('props', { keyPath: 'id' })
      store.createIndex('coordinates', ['x', 'y', 'z'])
      store.createIndex('container', 'inside')
      req.result.createObjectStore('world')
    }
    req.onerror = () => reject(req.error)
    req.onsuccess = () => resolve(req.result)
  })
  db.onversionchange = () => db.close()
  const [objects, version] = await new Promise((resolve, reject) => {
    const tx = db.transaction(['props', 'world'])
    const read = tx.objectStore('props').getAll(),
      revision = tx.objectStore('world').get('revision')
    tx.oncomplete = () => resolve([read.result, revision.result || 0])
    tx.onabort = () => reject(tx.error)
  })
  const vault = {
    items: objects,
    revision: version,
    async commit(next) {
      const old = vault.items
      await new Promise((resolve, reject) => {
        const tx = db.transaction(['props', 'world'], 'readwrite')
        const props = tx.objectStore('props'),
          world = tx.objectStore('world')
        const revision = world.get('revision')
        revision.onsuccess = () => {
          if ((revision.result || 0) !== vault.revision) {
            tx.abort()
            return
          }
          for (const o of next) if (!old.includes(o)) props.put(o)
          for (const o of old) if (!next.some((n) => n.id === o.id)) props.delete(o.id)
          world.put(vault.revision + 1, 'revision')
        }
        tx.onabort = () => reject(tx.error || Error('The world changed in another tab. Reload to see it.'))
        tx.oncomplete = () => {
          vault.items = next
          vault.revision++
          resolve()
        }
      })
    },
  }
  if (!version) await vault.commit(initial())
  return vault
}
