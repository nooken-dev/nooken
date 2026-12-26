import * as THREE from 'three'

export const limbs = ['ThighL','CalfL','FootL','ThighR','CalfR','FootR','ArmL','ForearmL','HandL','ArmR','ForearmR','HandR']

// Kitt's GLB stores a flattened skeleton, while the live joints are nested.
export function courierRig(player, portal) {
  const skin = portal.getObjectByName('Courier')
  const links = ['Body', 'Head', ...limbs].map(name => {
    const bone = skin.skeleton.getBoneByName(name)
    const part = player.getObjectByName(name)
    return { bone, part, rest: new THREE.Matrix4().makeRotationFromQuaternion(bone.quaternion) }
  })
  skin.frustumCulled = false
  const matrix = new THREE.Matrix4()
  const inverse = new THREE.Matrix4()
  return {
    pose() {
      player.updateWorldMatrix(true, true)
      inverse.copy(player.matrixWorld).invert()
      for (const { part, bone, rest } of links) {
        matrix.multiplyMatrices(inverse, part.matrixWorld).multiply(rest)
        matrix.decompose(bone.position, bone.quaternion, bone.scale)
      }
    },
    // For the embedded GoThere clip the armature drives the rigid attachments.
    travel() {
      for (const { part, bone, rest } of links) {
        if (!['Head','FootL','FootR'].includes(part.name)) continue
        player.attach(part)
        bone.updateMatrix()
        matrix.copy(rest).invert().premultiply(bone.matrix)
        matrix.decompose(part.position, part.quaternion, part.scale)
      }
    }
  }
}

export function messengerRig(resident, messenger) {
  const part = name => resident.getObjectByName(name)
  const body = messenger.getObjectByName('Torso')
  const head = messenger.getObjectByName('Head')
  // The underlying otter still supplies all joint transforms and stationery.
  resident.traverse(mesh => {
    if (mesh.isMesh && !['Notebook','Pencil'].includes(mesh.name)) mesh.layers.disableAll()
  })
  for (const name of ['ArmL', 'ArmR']) part(name).position.add(new THREE.Vector3(0, -.108, .093))
  resident.updateMatrixWorld(true)
  messenger.updateMatrixWorld(true)
  const bones = limbs.map(name => {
    const bone = new THREE.Bone()
    bone.name = 'Hermes' + name
    part(name).add(bone)
    return bone
  })
  resident.updateMatrixWorld(true)
  const skeleton = new THREE.Skeleton(bones)
  for (const [name, start] of [['Feet', -1], ['Right', 6], ['Left', 9]]) {
    const source = messenger.getObjectByName(name)
    const rest = source.matrixWorld.clone()
    if (start >= 0) rest.copyPosition(bones[start].matrixWorld)
    source.traverse(mesh => {
      if (!mesh.isMesh || (mesh !== source && mesh.parent !== source) || mesh === body) return
      const geometry = mesh.geometry.clone()
      const pos = geometry.attributes.position
      const joints = new Uint16Array(pos.count * 4)
      const weights = new Float32Array(joints.length)
      for (let i = 0; i < pos.count; i++) {
        const y = pos.getY(i)
        const side = start >= 0 ? start : pos.getX(i) < 0 ? 0 : 3
        const bend = start >= 0 ? THREE.MathUtils.smoothstep(-y,.125,.192) : 1 - THREE.MathUtils.smoothstep(y,.206,.293)
        const tip = start >= 0 ? THREE.MathUtils.smoothstep(-y,.241,.289) : 1 - THREE.MathUtils.smoothstep(y,.077,.123)
        joints.set([side, side + 1, side + 2], i * 4)
        weights.set([1 - bend, bend - tip, tip], i * 4)
      }
      geometry.applyMatrix4(rest)
      geometry.setAttribute('skinIndex', new THREE.BufferAttribute(joints, 4))
      geometry.setAttribute('skinWeight', new THREE.BufferAttribute(weights, 4))
      const skin = new THREE.SkinnedMesh(geometry, mesh.material)
      skin.name = 'Hermes ' + name
      skin.frustumCulled = false
      resident.add(skin)
      skin.bind(skeleton, new THREE.Matrix4())
    })
  }
  for (const name of ['Right','Left','Slate']) body.getObjectByName(name).removeFromParent()
  part('Head').add(head)
  part('Body').add(body)
  return { HermesHead: head, HermesBody: body }
}

export function fieldKit(kit, root) {
  const Socket = new THREE.Group()
  root.add(Socket)
  function piece(name, parent) {
    const node = kit.getObjectByName(name).clone()
    node.position.set(0, 0, 0)
    node.material = new THREE.MeshStandardMaterial({
      vertexColors: !!node.geometry.attributes.color, roughness: .68,
      transparent: name === 'Glass', opacity: name === 'Glass' ? .2 : 1
    })
    parent.add(node)
    return node
  }
  const lens = piece('Lens', Socket)
  piece('Glass', lens)
  const folder = piece('Folder', Socket)
  const sheet = piece('Sheet', folder)
  const terminal = piece('Terminal', Socket)
  const lid = piece('Lid', terminal)
  const cursor = piece('Cursor', lid)
  const check = new THREE.Group()
  Socket.add(check)
  const keys = ['Approve','Decline'].map((name, i) => {
    const base = piece('ButtonBase', check)
    base.position.x = i ? .317 : -.317
    const key = piece(name, base)
    const face = piece('KeyFace', key)
    face.position.z = .092
    face.material.vertexColors = false
    face.material.color.set(i ? 0xbd4239 : 0x228153)
    return key
  })
  return { Socket, lens, folder, sheet, terminal, lid, cursor, check, approve: keys[0], decline: keys[1] }
}
