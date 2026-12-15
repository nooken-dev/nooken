// OpenCode 2.5.1 server plugin. This file is loaded from a private runtime
// directory by one --standalone terminal. Only the event kind, opaque IDs and
// allowlisted tool names are used. No message, tool arguments or answers leave.
import { constants, openSync, closeSync, fstatSync, writeSync } from "node:fs"

const types = [
  "session.execution.started", "session.execution.succeeded",
  "session.execution.interrupted", "session.execution.failed",
  "session.step.started", "session.tool.input.started", "session.text.started",
  "session.shell.started", "session.shell.ended", "session.deleted",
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
    // A stopped game or a closed client must not block startup or a turn.
    let fd
    const controller = new AbortController()
    function close() {
      controller.abort()
      if (fd !== undefined) {
        try { closeSync(fd) } catch {}
        fd = undefined
      }
    }
    try {
      fd = openSync(new URL("../events", import.meta.url),
        constants.O_WRONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK)
      if (!fstatSync(fd).isFIFO()) return close()
    } catch {
      return close()
    }

    // Each client can have several sessions or subagents. A background
    // completion cannot clear an unanswered form in another session.
    const runs = new Map()
    const waiting = new Map()
    let last
    function update({type, data}) {
      const session = type === "form.created" ? data.form.sessionID : data.sessionID
      if (!session) return
      let state
      let finished
      switch (type) {
        case "session.execution.started":
        case "session.step.started":
          state = "T"
          break
        case "session.shell.started":
          state = "C"
          break
        case "session.tool.input.started":
          state = tools.get(data.name) ?? "U"
          break
        case "session.text.started":
          state = "A"
          break
        case "form.created":
          waiting.set(data.form.id, session)
          break
        case "permission.asked":
          waiting.set(data.id, session)
          break
        case "form.replied":
        case "form.cancelled":
        case "permission.replied":
          if (!waiting.delete(data.requestID ?? data.id)) return
          state = "T"
          break
        case "session.execution.succeeded":
        case "session.shell.ended":
          finished = "D"
          break
        case "session.execution.failed":
          finished = "F"
          break
        case "session.execution.interrupted":
        case "session.deleted":
          finished = "I"
          break
        default:
          return
      }
      if (finished) {
        let known = runs.delete(session)
        for (const [id, owner] of waiting) {
          if (owner === session) {
            waiting.delete(id)
            known = true
          }
        }
        if (!known) return
      }
      if (state) {
        runs.delete(session)
        runs.set(session, state)
      }
      let next = finished
      for (const active of runs.values()) next = active
      if (waiting.size) next = "?"
      if (!next || last === next) return
      writeSync(fd, next)
      last = next
    }

    async function listen() {
      for await (const event of ctx.event.subscribe({types, signal: controller.signal})) {
        update(event)
      }
    }
    void listen().then(close, close)
    return close
  }
}
