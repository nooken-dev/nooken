// The supported Electron builds can initialize asynchronous storage even when
// only an unprotected fallback is available. Require the native Linux format
// before using the store, and check every result before it can be persisted.
const nativeBackends = new Set(['gnome_libsecret', 'kwallet', 'kwallet5', 'kwallet6'])
const nativePrefix = Buffer.from('v11')
const unavailable = 'OS-backed credential storage is unavailable'

function protectedBytes(bytes) {
  return Buffer.isBuffer(bytes) && bytes.length > nativePrefix.length &&
    bytes.subarray(0, nativePrefix.length).equals(nativePrefix)
}

function nativeStore(storage, timeoutMs = 2500) {
  let initializing

  async function withinDeadline(promise) {
    let timer
    try {
      return await Promise.race([
        promise,
        new Promise((_, reject) => {
          timer = setTimeout(() => reject(new Error('The system credential store did not respond')), timeoutMs)
        }),
      ])
    } finally {
      clearTimeout(timer)
    }
  }

  async function verify() {
    if (!nativeBackends.has(storage.getSelectedStorageBackend())) return false
    if (!(await storage.isAsyncEncryptionAvailable())) return false
    const probe = await storage.encryptStringAsync('Puffin Bay keyring check')
    return protectedBytes(probe)
  }

  function available() {
    // Reuse any pending native request when the application retries a lookup.
    initializing ??= verify().then((protectedStore) => {
      if (!protectedStore) initializing = undefined
      return protectedStore
    }, (error) => {
      initializing = undefined
      throw error
    })
    return withinDeadline(initializing)
  }

  async function requireStore() {
    if (!(await available())) throw new Error(unavailable)
  }

  return {
    available,
    async encrypt(value) {
      await requireStore()
      const bytes = await withinDeadline(storage.encryptStringAsync(value))
      if (!protectedBytes(bytes)) throw new Error(unavailable)
      return bytes
    },
    async decrypt(value) {
      await requireStore()
      const result = await withinDeadline(storage.decryptStringAsync(Buffer.from(value)))
      if (result.isTemporarilyUnavailable || typeof result.result !== 'string') {
        throw new Error(unavailable)
      }
      return result.result
    },
  }
}

function replaceOnce(source, before, after) {
  const at = source.indexOf(before)
  if (at < 0 || source.indexOf(before, at + before.length) >= 0) {
    throw new Error('Unexpected T3 credential storage declaration')
  }
  return source.slice(0, at) + after + source.slice(at + before.length)
}

// Called only after the launcher's existing digest verification of main.cjs.
// Keep the Effect error types and catalog format from the pinned T3 release.
function patchCredentialStorage(source, helperPath) {
  const start = source.indexOf('return ElectronSafeStorage.of({')
  const end = source.indexOf('\nconst layer$52 = effect(ElectronSafeStorage, make$47);', start)
  if (start < 0 || end < 0) throw new Error('Unexpected T3 credential storage section')
  const helper = `require(${JSON.stringify(helperPath)}).nativeStore(electron.safeStorage)`
  const adapt = (code, before, after) => replaceOnce(code, `try_({\n${before}`, `tryPromise({\n${after}`)
  let storage = source.slice(start, end)
  storage = adapt(storage, '\t\t\ttry: () => electron.safeStorage.isEncryptionAvailable(),',
    '\t\t\ttry: () => puffinNativeStore.available(),')
  storage = adapt(storage, '\t\t\t\ttry: () => electron.safeStorage.encryptString(value),',
    '\t\t\t\ttry: () => puffinNativeStore.encrypt(value),')
  storage = adapt(storage, '\t\t\t\ttry: () => electron.safeStorage.decryptString(Buffer.from(value)),',
    '\t\t\t\ttry: () => puffinNativeStore.decrypt(value),')
  let patched = source.slice(0, start) + `const puffinNativeStore = ${helper};\n` + storage + source.slice(end)

  // A fresh profile with no legacy connections has nothing for the keyring.
  const migration = 'const migrateLegacyCatalog = gen(function* () {'
  const check = 'if (!(yield* encryptionAvailable)) return none$2();'
  const empty = 'if (records.length === 0) return none$2();'
  patched = replaceOnce(patched, `${migration}\n\t\t${check}`, migration)
  patched = replaceOnce(patched, empty, `${empty}\n\t\t${check}`)

  // A timed-out decryption cannot distinguish a locked store from damaged data.
  // Preserve the catalog and surface the failure, including during a save.
  return replaceOnce(patched,
    'preserveUndecryptableCatalog(snapshot.raw, encryptedCatalog, error).pipe(as(none$2()))',
    'fail$8(new DesktopConnectionCatalogStoreProtectionError({ operation: "decrypt-catalog", catalogPath, cause: error }))')
}

module.exports = { nativeStore, patchCredentialStorage }
