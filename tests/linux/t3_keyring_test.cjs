const assert = require('node:assert/strict')
const { test } = require('node:test')
const { nativeStore } = require('../../platform/linux/bridge/scripts/desktop/t3-preview/t3_keyring.cjs')

function storage(overrides = {}) {
  return {
    getSelectedStorageBackend: () => 'gnome_libsecret',
    isAsyncEncryptionAvailable: async () => true,
    encryptStringAsync: async () => Buffer.from('v11mock protected output'),
    decryptStringAsync: async () => ({ result: 'fixture secret' }),
    ...overrides,
  }
}

test('the native store opens existing bytes asynchronously', async () => {
  const original = Buffer.from('v11fixture ciphertext')
  const native = nativeStore(storage({
    decryptStringAsync: async (input) => {
      assert.deepEqual(input, original)
      return { result: 'fixture secret' }
    },
  }))
  assert.equal(await native.decrypt(original), 'fixture secret')
})

test('an unavailable keyring gets one bounded initialization attempt', async () => {
  let probes = 0
  const native = nativeStore(storage({
    isAsyncEncryptionAvailable: () => {
      probes++
      return new Promise(() => {})
    },
  }), 20)
  await assert.rejects(native.available(), /did not respond/)
  await assert.rejects(native.available(), /did not respond/)
  assert.equal(probes, 1)
})

test('a provider must prove OS-backed storage before it receives a credential', async () => {
  const inputs = []
  const native = nativeStore(storage({
    encryptStringAsync: async (input) => {
      inputs.push(input)
      return Buffer.from('unprotected')
    },
  }))
  assert.equal(await native.available(), false)
  await assert.rejects(native.encrypt('fixture secret'), /OS-backed/)
  assert.ok(inputs.length > 0 && inputs.every((value) => value !== 'fixture secret'))
})

test('a downgrade after initialization cannot produce a catalog payload', async () => {
  let encryptions = 0
  const native = nativeStore(storage({
    encryptStringAsync: async () => (
      ++encryptions === 1 ? Buffer.from('v11mock protected output') : Buffer.from('unprotected')
    ),
  }))
  await assert.rejects(native.encrypt('fixture secret'), /OS-backed/)
})

test('the store rejects temporarily unavailable decryptions', async () => {
  const native = nativeStore(storage({
    decryptStringAsync: async () => ({ isTemporarilyUnavailable: true }),
  }))
  await assert.rejects(native.decrypt(Buffer.from('v11fixture ciphertext')), /OS-backed/)
})
