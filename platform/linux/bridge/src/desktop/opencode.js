// OpenCode 2.5.1 TUI plugin, private to one --standalone terminal. Only
// launch-local numbers, status, chat titles, model IDs and permission summaries cross the FIFO.
import { constants, openSync, closeSync, fstatSync, readSync, writeSync } from "node:fs"

const types = [
  "session.execution.started", "session.execution.succeeded",
  "session.execution.interrupted", "session.execution.failed",
  "session.step.started", "session.tool.input.started", "session.text.started",
  "session.shell.started", "session.shell.ended", "session.created",
  "session.archived", "session.unarchived", "session.deleted",
  "form.created", "form.replied", "form.cancelled",
  "permission.asked", "permission.replied"
]

const tools = new Map([
  ["glob", "S"], ["grep", "S"], ["list", "S"], ["read", "R"],
  ["edit", "E"], ["write", "E"], ["apply_patch", "E"],
  ["bash", "C"], ["shell", "C"], ["execute", "C"],
  ["websearch", "W"], ["webfetch", "W"]
])

export default {
  id: "puffin-bay",
  setup(ctx) {
    let events, select, decisions, timer
    const controller = new AbortController()
    function close() {
      controller.abort()
      clearInterval(timer)
      if (events !== undefined) try { closeSync(events) } catch {}
      if (select !== undefined) try { closeSync(select) } catch {}
      if (decisions !== undefined) try { closeSync(decisions) } catch {}
      events = select = decisions = undefined
    }
    try {
      const flags = constants.O_NOFOLLOW | constants.O_NONBLOCK
      events = openSync(new URL("../events", import.meta.url), flags | constants.O_WRONLY)
      select = openSync(new URL("../select", import.meta.url), flags | constants.O_RDONLY)
      decisions = openSync(new URL("../permission", import.meta.url), flags | constants.O_RDONLY)
      if (![events, select, decisions].every(fd => fstatSync(fd).isFIFO())) return close()
    } catch {
      return close()
    }

    // TUI memory survives plugin reconciliation but is never saved to disk.
    // Never recycle an index, even after its tab closes or moves.
    const [{ sessions }] = ctx.storage.memory("workers", { initial: { sessions: new Map() } })
    const permissionApi = ctx.client.permission
    function worker(session, parent) {
      let entry = sessions.get(session)
      if (!entry) {
        entry = { id: sessions.size + 1, parent: 0, tab: 0, waiting: new Set(), permissions: new Map() }
        sessions.set(session, entry)
      }
      if (parent && parent !== session) entry.parent = worker(parent).id
      return entry
    }

    // Writes are atomic and nonblocking. If the game falls behind, retry
    // only the latest state per worker, including any pending question.
    const pending = new Map()
    function send(key, line) {
      try {
        writeSync(events, line)
        pending.delete(key)
      } catch (error) {
        if (error.code !== "EAGAIN") return close()
        pending.set(key, line)
      }
    }
    function publish(sessionID, entry, tabTitle) {
      const marker = entry.waiting.size ? "?" : entry.state
      if (!marker) return
      const approval = nextPermission(entry)
      const title = (ctx.data.session.get(sessionID)?.title ?? tabTitle ?? "").trim().slice(0, 160)
      const suffix = title || approval || entry.model
        ? ` ${JSON.stringify([title, approval ? [approval.number, approval.prompt] : null, entry.model ?? null])}`
        : ""
      const line = `${marker} ${entry.id} ${entry.parent} ${entry.tab}${suffix}\n`
      if (entry.last === line) return
      send(entry.id, line)
      entry.last = line
    }

    function nextPermission(entry) {
      return entry.permissions?.get(entry.waiting.values().next().value)
    }

    function rememberPermission(entry, data) {
      entry.waiting.add(data.id)
      entry.permissions ??= new Map()
      if (typeof permissionApi?.reply !== "function" || entry.permissions.has(data.id)) return
      const { action, resources } = data
      // Use only the native permission scope. Keep tool input, metadata and
      // results out of the game, and use the native prompt for long scopes.
      const clean = word => typeof word === "string" && word.length && !/[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]/u.test(word)
      if (!clean(action) || !Array.isArray(resources) || !resources.every(clean)) return
      const prompt = [action, ...resources].join("\n")
      if (Buffer.byteLength(JSON.stringify(prompt)) > 1024) return
      const number = (entry.permissionSerial ?? 0) + 1
      if (number > 0xffffffff) return
      entry.permissionSerial = number
      entry.permissions.set(data.id, { id: data.id, number, prompt })
    }

    function update({type, data}) {
      if (!data) return
      const session = type === "form.created" ? data.form.sessionID : data.sessionID
      if (!session) return
      if (type === "session.created") {
        worker(session, data.parentID)
        return
      }
      const entry = worker(session, ctx.data.session.get(session)?.parentID)
      if (type === "session.unarchived") {
        entry.archived = false
        entry.state = undefined
        return
      }
      if (entry.archived) return
      switch (type) {
        case "session.execution.started":
          entry.state = "T"
          break
        case "session.step.started": {
          const { id, providerID } = data.model ?? {}
          if (typeof id === "string" && id) {
            const model = providerID ? `${providerID}/${id}` : id
            if (/^[A-Za-z0-9_.:/+@-]{1,128}$/.test(model)) entry.model = model
          }
          entry.state = "T"
          break
        }
        case "session.shell.started":
          entry.state = "C"
          break
        case "session.tool.input.started":
          entry.state = tools.get(data.name) ?? "U"
          break
        case "session.text.started":
          entry.state = "A"
          break
        case "form.created":
          entry.waiting.add(data.form.id)
          break
        case "permission.asked":
          rememberPermission(entry, data)
          break
        case "form.replied":
        case "form.cancelled":
        case "permission.replied":
          if (!entry.waiting.delete(data.requestID ?? data.id)) return
          entry.permissions?.delete(data.requestID ?? data.id)
          entry.state = "T"
          break
        case "session.execution.succeeded":
        case "session.shell.ended":
        case "session.execution.failed":
        case "session.execution.interrupted":
          if (!entry.last) return
          entry.waiting.clear()
          entry.permissions?.clear()
          entry.state = type === "session.execution.failed" ? "F"
            : type === "session.execution.interrupted" ? "I" : "D"
          break
        case "session.archived":
        case "session.deleted":
          entry.archived = true
          if (!entry.last) return
          entry.waiting.clear()
          entry.permissions?.clear()
          entry.state = "I"
          break
        default:
          return
      }
      publish(session, entry)
    }

    // Navigation and permission replies have independent fixed-size messages.
    // Neither writes terminal input or addresses a conversation by its title.
    const requests = Buffer.alloc(64)
    function navigate() {
      let count
      try {
        count = readSync(select, requests, 0, requests.length, null)
      } catch (error) {
        if (error.code !== "EAGAIN") close()
        return
      }
      if (count < 4 || count % 4) return
      const requested = requests.readUInt32LE(count - 4)
      for (const [sessionID, entry] of sessions) {
        if (entry.id === requested && entry.last && !entry.archived && entry.state !== "I") {
          if (ctx.ui.router.current().sessionID !== sessionID) {
            ctx.ui.router.navigate({type: "session", sessionID})
          }
          return
        }
      }
    }

    const decision = Buffer.alloc(12)
    function answer() {
      let count
      try {
        count = readSync(decisions, decision, 0, decision.length, null)
      } catch (error) {
        if (error.code !== "EAGAIN") close()
        return
      }
      if (count !== decision.length) return
      const workerID = decision.readUInt32LE(0)
      const request = decision.readUInt32LE(4)
      const choice = decision.readUInt32LE(8)
      if (choice !== 1 && choice !== 2) return
      for (const [sessionID, entry] of sessions) {
        if (entry.id !== workerID || entry.archived) continue
        const permission = nextPermission(entry)
        if (!permission || permission.number !== request || permission.sending) return
        permission.sending = true
        // Keep the prompt until the server reports its real resolution.
        void permissionApi.reply({sessionID, requestID: permission.id, decision: choice === 1 ? "once" : "reject"})
          .catch(() => { permission.sending = false })
        return
      }
    }

    let selected
    let visible = new Set()
    function refresh() {
      for (const [key, line] of pending) send(key, line)
      navigate()
      answer()
      // Only inspect this TUI's actual tabs. Listing session history here
      // would resurrect tasks from previous terminal launches.
      const tabs = new Set()
      for (const [index, {sessionID, title}] of ctx.ui.tabs.list().entries()) {
        if (!sessionID || ctx.data.session.get(sessionID)?.time?.archived) continue
        const entry = worker(sessionID)
        if (entry.archived) continue
        tabs.add(sessionID)
        entry.tab = index + 1
        entry.state ??= "H"
        publish(sessionID, entry, title)
      }
      for (const sessionID of visible) {
        if (tabs.has(sessionID)) continue
        const entry = sessions.get(sessionID)
        entry.tab = 0
        const unstarted = entry.state === "H"
        if (unstarted) entry.state = "I"
        publish(sessionID, entry)
        if (unstarted) entry.state = undefined
      }
      visible = tabs
      // A child route leaves its root tab active. Only the actual route
      // identifies the exact conversation being read.
      const route = ctx.ui.router.current()
      const current = route.type === "session" && sessions.get(route.sessionID)
      const id = current && current.last && !current.archived ? current.id : 0
      if (id && !tabs.has(route.sessionID)) publish(route.sessionID, current)
      if (id === selected) return
      selected = id
      send(0, `@ ${id} 0 0\n`)
    }

    async function listen() {
      for await (const event of ctx.client.event.subscribe({types, signal: controller.signal})) {
        update(event)
      }
    }
    // Replay current states if a configuration change reopened the FIFO.
    for (const [sessionID, entry] of sessions) {
      entry.last = undefined
      publish(sessionID, entry)
    }
    timer = setInterval(() => {
      try { refresh() } catch { close() }
    }, 100)
    void listen().then(close, close)
    return close
  }
}
