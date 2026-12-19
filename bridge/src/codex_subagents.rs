//! Visual activity for one app-server turn. The position in this list is
//! the only identity sent to Godot. A follow-up reuses the same position.
use super::activity;
use serde_json::{Value, json};

#[derive(Default)]
pub(super) struct Subagents(Vec<Agent>);

struct Agent {
    thread: String,
    turn: String,
    step: Value,
    model: String,
    resolved_model: bool,
}

fn id(value: &Value) -> Option<&str> {
    value.as_str().filter(|s| !s.is_empty() && s.len() <= 128)
}

impl Agent {
    fn finished(&self) -> bool {
        matches!(self.step["activity"].as_str(), Some("done" | "failed"))
    }

    fn set(&mut self, step: Value) -> bool {
        if self.step == step {
            return false;
        }
        self.step = step;
        true
    }

    fn set_model(&mut self, model: &Value, resolved: bool) -> bool {
        let Some(model) = model.as_str().map(str::trim).filter(|s| {
            !s.is_empty()
                && s.len() <= 96
                && s.bytes()
                    .all(|c| c.is_ascii_alphanumeric() || b"-_./:@+ ".contains(&c))
        }) else {
            return false;
        };
        if self.resolved_model && !resolved {
            return false;
        }
        self.resolved_model |= resolved;
        if self.model == model {
            return false;
        }
        self.model = model.to_owned();
        true
    }

    fn snapshot(&self) -> Value {
        let mut step = self.step.clone();
        if !self.model.is_empty() {
            step["model"] = json!(self.model);
        }
        step
    }
}

impl Subagents {
    fn find(&mut self, thread: &str) -> Option<&mut Agent> {
        self.0.iter_mut().find(|a| a.thread == thread)
    }

    fn add(&mut self, thread: &str) -> bool {
        // Bound even a malformed stream of spawn events. Keep completed
        // agents for the life of this turn so their markers stay reviewable.
        if self.0.len() >= 64 || self.find(thread).is_some() {
            return false;
        }
        self.0.push(Agent {
            thread: thread.to_owned(),
            turn: String::new(),
            step: json!({"activity":"think"}),
            model: String::new(),
            resolved_model: false,
        });
        true
    }

    // Older app-servers report the recipients of a successful spawn and
    // later wait results. A wait alone does not establish ownership.
    fn collaboration(&mut self, root: &str, sender: &str, item: &Value) -> bool {
        if item["senderThreadId"] != sender || item["status"] != "completed" {
            return false;
        }
        let mut changed = false;
        for thread in item["receiverThreadIds"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(id)
        {
            if thread == root || thread == sender {
                continue;
            }
            if item["tool"] == "spawnAgent" {
                changed |= self.add(thread);
            }
            let Some(agent) = self.find(thread) else {
                continue;
            };
            if item["tool"] == "spawnAgent" {
                changed |= agent.set_model(&item["model"], false);
            }
            if agent.finished() {
                continue;
            }
            let state = match item["agentsStates"][thread]["status"].as_str() {
                Some("completed") => "done",
                Some("errored" | "interrupted" | "shutdown" | "notFound") => "failed",
                _ => continue,
            };
            changed |= agent.set(json!({"activity":state}));
        }
        changed
    }

    fn item(&mut self, root: &str, sender: &str, method: &str, item: &Value) -> bool {
        if item["type"] == "subAgentActivity" {
            let Some(thread) = id(&item["agentThreadId"]) else {
                return false;
            };
            if thread == root || thread == sender {
                return false;
            }
            let state = match item["kind"].as_str() {
                Some("started") => {
                    let added = self.add(thread);
                    let identified = self
                        .find(thread)
                        .is_some_and(|agent| agent.set_model(&item["model"], true));
                    return added || identified;
                }
                Some("completed") => "done",
                Some("interrupted") => "failed",
                _ => return false,
            };
            return self
                .find(thread)
                .is_some_and(|a| !a.finished() && a.set(json!({"activity":state})));
        }
        if method == "item/completed" && item["type"] == "collabAgentToolCall" {
            return self.collaboration(root, sender, item);
        }
        if sender == root {
            return false;
        }
        let step = if method == "item/started" {
            activity::started(item)
        } else {
            activity::completed(item)
        };
        let Some(mut step) = step else { return false };
        step.as_object_mut().unwrap().retain(|k, _| {
            matches!(
                k.as_str(),
                "activity" | "file" | "count" | "browser" | "source"
            )
        });
        self.find(sender).is_some_and(|a| a.set(step))
    }

    pub(super) fn observe(
        &mut self,
        root: &str,
        live: &str,
        method: &str,
        p: &Value,
    ) -> Option<Value> {
        if root.is_empty() || live.is_empty() {
            return None;
        }
        let thread = id(&p["threadId"])?;
        let changed = match method {
            "turn/started" | "turn/completed" if thread != root => {
                let turn = &p["turn"];
                let current = id(&turn["id"])?;
                if !turn["rootTurnId"].is_null() && turn["rootTurnId"] != live {
                    return None;
                }
                // A child may start before the parent's spawn result arrives.
                // Older servers omit rootTurnId, requiring an explicit link.
                if method == "turn/started" {
                    let added = turn["rootTurnId"] == live && self.add(thread);
                    let agent = self.find(thread)?;
                    if agent.turn == current {
                        return None;
                    }
                    agent.turn = current.to_owned();
                    added || agent.set(json!({"activity":"think"}))
                } else {
                    let agent = self.find(thread)?;
                    if !agent.turn.is_empty() && agent.turn != current {
                        return None;
                    }
                    let state = match turn["status"].as_str()? {
                        "completed" => "done",
                        "interrupted" | "failed" => "failed",
                        _ => return None,
                    };
                    agent.set(json!({"activity":state}))
                }
            }
            "item/started" | "item/completed" => {
                let current = id(&p["turnId"])?;
                if thread == root {
                    if current != live {
                        return None;
                    }
                } else {
                    let agent = self.find(thread)?;
                    if agent.finished() || (!agent.turn.is_empty() && agent.turn != current) {
                        return None;
                    }
                    if agent.turn.is_empty() {
                        agent.turn = current.to_owned();
                    }
                }
                self.item(root, thread, method, &p["item"])
            }
            _ => return None,
        };
        changed.then(|| {
            let children: Value = self
                .0
                .iter()
                .enumerate()
                .map(|(i, a)| ((i + 1).to_string(), a.snapshot()))
                .collect();
            json!({"subagents":children})
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn resolved_child_model_survives_activity_and_a_late_spawn_result() {
        let mut agents = Subagents::default();
        let mut see = |method, p: Value| agents.observe("parent", "live", method, &p);
        let started = see("item/started", json!({"threadId":"parent","turnId":"live","item":{
            "type":"subAgentActivity","kind":"started","agentThreadId":"child","model":"gpt-6.2-sol"}})).unwrap();
        assert_eq!(started["subagents"]["1"]["model"], "gpt-6.2-sol");
        assert!(
            see(
                "item/completed",
                json!({"threadId":"parent","turnId":"live","item":{
            "type":"collabAgentToolCall","tool":"spawnAgent","senderThreadId":"parent",
            "status":"completed","receiverThreadIds":["child"],"model":"gpt-6.2"}})
            )
            .is_none()
        );
        let reply = see(
            "item/started",
            json!({"threadId":"child","turnId":"sub-turn","item":{
            "type":"agentMessage","text":"private"}}),
        )
        .unwrap();
        assert_eq!(
            reply["subagents"]["1"],
            json!({"activity":"reply","model":"gpt-6.2-sol"})
        );
    }

    #[test]
    fn two_children_share_neither_tool_activity_nor_private_data() {
        let mut agents = Subagents::default();
        let mut see = |method, p: Value| agents.observe("parent", "live", method, &p);
        let spawn = json!({"threadId":"parent","turnId":"live","item":{
            "type":"subAgentActivity","kind":"started","agentThreadId":"first","agentPath":"/root/private"}});
        let first = see("item/started", spawn.clone()).unwrap();
        assert_eq!(first, json!({"subagents":{"1":{"activity":"think"}}}));
        assert!(see("item/completed", spawn).is_none());
        let second = see(
            "turn/started",
            json!({"threadId":"second","turn":{
            "rootTurnId":"live","id":"two","status":"inProgress"}}),
        )
        .unwrap();
        assert_eq!(second["subagents"]["2"]["activity"], "think");
        let read = see("item/started", json!({"threadId":"second","turnId":"two","item":{
            "type":"commandExecution","command":"cat private/harbour.txt","aggregatedOutput":"private output",
            "commandActions":[{"type":"read","path":"/private/harbour.txt"}]}})).unwrap();
        assert_eq!(
            read,
            json!({"subagents":{
                "1":{"activity":"think"},"2":{"activity":"read","file":"harbour.txt","count":1}
            }})
        );
        let reply = see(
            "item/started",
            json!({"threadId":"first","turnId":"one","item":{
            "type":"agentMessage","text":"private reply","questions":[{"title":"private"}]}}),
        )
        .unwrap();
        assert_eq!(reply["subagents"]["1"], json!({"activity":"reply"}));
        assert_eq!(reply["subagents"]["2"], read["subagents"]["2"]);
        let done = see(
            "item/completed",
            json!({"threadId":"parent","turnId":"live","item":{
            "type":"subAgentActivity","kind":"completed","agentThreadId":"first"}}),
        )
        .unwrap();
        assert_eq!(done["subagents"]["1"], json!({"activity":"done"}));
        let stopped = see(
            "turn/completed",
            json!({"threadId":"second","turn":{
            "rootTurnId":"live","id":"two","status":"interrupted"}}),
        )
        .unwrap();
        assert_eq!(
            stopped,
            json!({"subagents":{"1":{"activity":"done"},"2":{"activity":"failed"}}})
        );
    }

    #[test]
    fn legacy_spawn_and_wait_report_state_only_for_real_receivers() {
        let mut agents = Subagents::default();
        let mut see = |method, p: Value| agents.observe("parent", "live", method, &p);
        let mut call = json!({"threadId":"parent","turnId":"live","item":{
            "type":"collabAgentToolCall","tool":"spawnAgent","senderThreadId":"parent",
            "status":"completed","receiverThreadIds":["first"],"prompt":"private",
            "agentsStates":{"first":{"status":"pendingInit","message":null}}}});
        let first = see("item/completed", call.clone()).unwrap();
        assert_eq!(first, json!({"subagents":{"1":{"activity":"think"}}}));
        let read = json!({"threadId":"first","turnId":"one","item":{
            "type":"imageView","path":"private/jetty.png"}});
        assert_eq!(
            see("item/started", read.clone()).unwrap()["subagents"]["1"]["file"],
            "jetty.png"
        );
        call["item"]["tool"] = json!("wait");
        call["item"]["agentsStates"] =
            json!({"first":{"status":"completed","message":"private reply"}});
        let done = see("item/completed", call).unwrap();
        assert_eq!(done, json!({"subagents":{"1":{"activity":"done"}}}));
        assert!(see("item/started", read.clone()).is_none());
        let next = see(
            "turn/started",
            json!({"threadId":"first","turn":{"id":"two","rootTurnId":"live"}}),
        )
        .unwrap();
        assert_eq!(next, first);
        assert!(see("item/started", read).is_none());
        assert!(
            see(
                "turn/completed",
                json!({"threadId":"first","turn":{"id":"one","status":"completed"}})
            )
            .is_none()
        );
    }

    #[test]
    fn unrelated_threads_stale_turns_and_unsuccessful_spawns_do_not_create_workers() {
        let mut agents = Subagents::default();
        for (method, p) in [
            (
                "turn/started",
                json!({"threadId":"unrelated","turn":{"id":"t","rootTurnId":"elsewhere"}}),
            ),
            (
                "item/started",
                json!({"threadId":"unrelated","turnId":"t","item":{"type":"webSearch"}}),
            ),
            (
                "item/started",
                json!({"threadId":"parent","turnId":"old","item":{"type":"subAgentActivity","kind":"started","agentThreadId":"other"}}),
            ),
            (
                "item/completed",
                json!({"threadId":"parent","turnId":"live","item":{"type":"collabAgentToolCall","tool":"spawnAgent","status":"failed","senderThreadId":"parent","receiverThreadIds":["other"]}}),
            ),
            (
                "item/completed",
                json!({"threadId":"parent","turnId":"live","item":{"type":"collabAgentToolCall","tool":"spawnAgent","status":"completed","senderThreadId":"unknown","receiverThreadIds":["other"]}}),
            ),
            (
                "item/started",
                json!({"threadId":"parent","turnId":"live","item":{"type":"subAgentActivity","kind":"started","agentThreadId":"parent"}}),
            ),
            (
                "item/started",
                json!({"threadId":"parent","turnId":"live","item":{"type":"agentMessage","text":"spawn_agent"}}),
            ),
        ] {
            assert!(agents.observe("parent", "live", method, &p).is_none());
        }
    }
}
