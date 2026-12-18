// Runs only in opencode_loopback.py's disposable TUI. Observe OpenCode's
// actual route independently of the game plugin. Only fixture labels leave.
import { existsSync, writeFileSync } from "node:fs"

const marker = name => new URL("../project/" + name, import.meta.url)

async function run(ctx) {
  const options = { title: "Same", location: ctx.location }
  const first = await ctx.client.session.create(options)
  const second = await ctx.client.session.create(options)
  for (const session of [first, second]) {
    ctx.ui.tabs.open(session.id)
    ctx.ui.router.navigate({ type: "session", sessionID: session.id })
  }

  let parallel = false
  let displayed
  setInterval(async () => {
    const tabs = ctx.ui.tabs.list()
    if (!parallel && tabs.length === 2 && tabs.every(tab => tab.title === "Same" && tab.busy)) {
      parallel = true
      writeFileSync(marker("parallel"), "")
    }
    // On a child route the parent tab still reports itself as active.
    const id = ctx.ui.router.current().sessionID
    if (id === displayed) return
    displayed = id
    let label = ""
    if (id === first.id) label = "first"
    else if (id === second.id) label = "second"
    else if (id && (await ctx.client.session.get({sessionID: id})).parentID === first.id) label = "child"
    if (id === displayed) writeFileSync(marker("route"), label)
  }, 50)

  await Promise.all([
    ctx.client.session.prompt({ sessionID: first.id, text: "first" }),
    ctx.client.session.prompt({ sessionID: second.id, text: "second" }),
  ])
}

export default {
  id: "extra",
  setup(ctx) {
    const timer = setInterval(() => {
      if (!existsSync(marker("start"))) return
      clearInterval(timer)
      void run(ctx)
    }, 50)
  }
}
