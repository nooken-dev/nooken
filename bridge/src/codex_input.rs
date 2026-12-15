//! A private mailbox for one app-server process. Only the currently displayed
//! request can receive an answer. Godot never sees a transport id and the
//! worker thread remains the sole writer of the app-server's stdin.
use serde_json::{Map, Value, json};
use std::{collections::VecDeque, sync::Mutex};
use uuid::Uuid;

const STALE: &str = "That question is no longer waiting.";
const UNSUPPORTED: &str = "This question needs a different input method.";
const MAX_QUESTIONS: usize = 8;

#[derive(Default)]
pub(crate) struct Inbox(Mutex<VecDeque<Request>>);

#[derive(PartialEq)]
enum Destination {
    Tool(Value),
    Message(String),
}

struct Request {
    destination: Destination,
    question: Value,
    answers: Option<Map<String, Value>>,
}

fn text(value: &Value, limit: usize) -> Option<&str> {
    let s = value.as_str()?;
    (!s.trim().is_empty() && s.chars().count() <= limit && !s.contains('\0')).then_some(s)
}

// Copy only supported presentation fields. Unknown or oversized requests,
// including secret input, never enter Godot or the persisted transcript.
fn fields(list: &Value, asynchronous: bool) -> Option<Vec<Value>> {
    let rows = list.as_array()?;
    if !(1..=MAX_QUESTIONS).contains(&rows.len()) {
        return None;
    }
    let mut questions: Vec<Value> = Vec::with_capacity(rows.len());
    for (index, row) in rows.iter().enumerate() {
        if row.get("isSecret").is_some_and(|v| v != false) {
            return None;
        }
        let (id, header, title) = if asynchronous {
            (format!("answer{}", index + 1), "", &row["title"])
        } else {
            (
                text(&row["id"], 128)?.to_owned(),
                row["header"].as_str().unwrap_or(""),
                &row["question"],
            )
        };
        if header.chars().count() > 128 || questions.iter().any(|q| q["id"] == id) {
            return None;
        }
        let mut options = Vec::new();
        if !row["options"].is_null() {
            let choices = row["options"].as_array()?;
            if choices.len() > 12 {
                return None;
            }
            for choice in choices {
                let (label, description) = if asynchronous {
                    (text(choice, 300)?, "")
                } else {
                    (
                        text(&choice["label"], 300)?,
                        choice["description"].as_str().unwrap_or(""),
                    )
                };
                if description.chars().count() > 1024 {
                    return None;
                }
                options.push(json!({"label":label,"description":description}));
            }
        }
        questions.push(json!({
            "id":id,"header":header,"question":text(title,2400)?,
            "isOther":options.is_empty() || row["isOther"].as_bool().unwrap_or(true),
            "options":options
        }));
    }
    Some(questions)
}

fn event(queue: &VecDeque<Request>, note: &str) -> Value {
    if let Some(next) = queue.front() {
        json!({"activity":"question","state":"Question","note":"Needs your input","question":next.question})
    } else {
        json!({"activity":"think","state":"Working","note":note,"question":null})
    }
}

impl Inbox {
    fn push(
        &self,
        destination: Destination,
        blocking: bool,
        questions: Vec<Value>,
    ) -> Result<Option<Value>, &'static str> {
        let mut queue = self.0.lock().unwrap();
        if queue.len() >= 8 || queue.iter().any(|q| q.destination == destination) {
            return Err(UNSUPPORTED);
        }
        let question = json!({"request":Uuid::new_v4().simple().to_string(),"blocking":blocking,"questions":questions});
        if question.to_string().len() > 65536 {
            return Err(UNSUPPORTED);
        }
        queue.push_back(Request {
            destination,
            question,
            answers: None,
        });
        Ok((queue.len() == 1).then(|| event(&queue, "")))
    }

    pub(crate) fn request(
        &self,
        msg: &Value,
        thread: &str,
        turn: &str,
    ) -> Result<Option<Value>, &'static str> {
        let params = &msg["params"];
        if msg["method"] != "item/tool/requestUserInput"
            || thread.is_empty()
            || turn.is_empty()
            || params["threadId"] != thread
            || params["turnId"] != turn
            || !(msg["id"].as_i64().is_some() || text(&msg["id"], 256).is_some())
        {
            return Err(STALE);
        }
        let questions = fields(&params["questions"], false).ok_or(UNSUPPORTED)?;
        self.push(
            Destination::Tool(msg["id"].clone()),
            params["isBlocking"].as_bool().unwrap_or(true),
            questions,
        )
    }

    // Newer servers can also attach structured questions to async messages.
    // These are notifications. Answers use turn/steer with a turn precondition.
    pub(super) fn message(&self, item: &Value) -> Option<Value> {
        if item["type"] != "agentMessage" || item["delivery"] != "async" {
            return None;
        }
        let id = text(&item["id"], 256)?;
        self.push(
            Destination::Message(id.to_owned()),
            false,
            fields(&item["questions"], true)?,
        )
        .ok()
        .flatten()
    }

    pub(crate) fn answer(&self, args: &Value) -> Result<Value, String> {
        let mut queue = self.0.lock().unwrap();
        let entry = queue.front_mut().ok_or(STALE)?;
        if entry.question["request"] != args["request"] || entry.answers.is_some() {
            return Err(STALE.into());
        }
        let invalid = "Answer each question with up to 4096 characters.";
        let answers = args["answers"].as_object().ok_or(invalid)?;
        let questions = entry.question["questions"].as_array().ok_or(invalid)?;
        if answers.len() != questions.len()
            || questions.iter().any(|q| {
                let id = q["id"].as_str().unwrap();
                text(&args["answers"][id], 4096).is_none()
            })
        {
            return Err(invalid.into());
        }
        entry.answers = Some(answers.clone());
        Ok(json!({"accepted":true}))
    }

    pub(super) fn take(&self, thread: &str, turn: &str, steer_id: u64) -> Option<(Value, Value)> {
        let mut queue = self.0.lock().unwrap();
        let answers = queue.front_mut()?.answers.take()?;
        let current = queue.pop_front()?;
        let packet = match current.destination {
            Destination::Tool(id) => {
                let answers: Map<String, Value> = answers
                    .into_iter()
                    .map(|(id, a)| (id, json!({"answers":[a]})))
                    .collect();
                json!({"id":id,"result":{"answers":answers}})
            }
            Destination::Message(_) => {
                let values: Vec<_> = current.question["questions"]
                    .as_array()?
                    .iter()
                    .enumerate()
                    .map(|(i, q)| {
                        let reply = answers[q["id"].as_str().unwrap()].as_str().unwrap();
                        if answers.len() == 1 {
                            reply.to_owned()
                        } else {
                            format!("{}. {}", i + 1, reply)
                        }
                    })
                    .collect();
                json!({"id":steer_id,"method":"turn/steer","params":{
                    "threadId":thread,"expectedTurnId":turn,
                    "input":[{"type":"text","text":values.join("\n"),"text_elements":[]}]
                }})
            }
        };
        Some((packet, event(&queue, "Answer sent")))
    }

    pub(super) fn resolved(&self, id: &Value) -> Option<Value> {
        let mut queue = self.0.lock().unwrap();
        let pos = queue
            .iter()
            .position(|q| matches!(&q.destination,Destination::Tool(value) if value==id))?;
        queue.remove(pos);
        (pos == 0).then(|| event(&queue, "Question closed"))
    }

    pub(super) fn pending(&self) -> bool {
        !self.0.lock().unwrap().is_empty()
    }

    pub(crate) fn clear(&self) {
        self.0.lock().unwrap().clear();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn packet(id: Value) -> Value {
        json!({"id":id, "method":"item/tool/requestUserInput","params":{
            "threadId":"studio","turnId":"live","isBlocking":false,
            "questions":[
                {"id":"color","header":"Paint","question":"Choose a color","options":[{"label":"Blue","description":"Deep"}],"isOther":true},
                {"id":"name","header":"Title","question":"Which title?","options":null}
            ]
        }})
    }

    #[test]
    fn answer_the_same_turn_once_and_advance_to_next_question() {
        let inbox = Inbox::default();
        let first = inbox
            .request(&packet(json!(0)), "studio", "live")
            .unwrap()
            .unwrap();
        let q = &first["question"];
        assert_eq!(first["activity"], "question");
        assert_eq!(q["blocking"], false);
        assert_eq!(q["questions"][1]["options"], json!([]));
        assert!(
            inbox
                .request(&packet(json!("other")), "studio", "live")
                .unwrap()
                .is_none()
        );
        let reply = json!({"request":q["request"],"answers":{"color":"Blue","name":"Pool"}});
        let mut short = reply.clone();
        short["answers"]["name"] = Value::String(" ".into());
        assert!(inbox.answer(&short).is_err());
        let mut old = reply.clone();
        old["request"] = json!("another");
        assert!(inbox.answer(&old).is_err());
        assert!(inbox.answer(&reply).is_ok());
        assert!(inbox.answer(&reply).is_err());
        let (rpc, next) = inbox.take("studio", "live", 5).unwrap();
        assert_eq!(
            rpc,
            json!({"id":0,"result":{"answers":{"color":{"answers":["Blue"]},"name":{"answers":["Pool"]}}}})
        );
        assert_eq!(next["activity"], "question");
        assert_ne!(next["question"]["request"], q["request"]);
        assert!(!next.to_string().contains("Pool"));
        assert!(inbox.answer(&reply).is_err());
        assert!(inbox.resolved(&json!(0)).is_none());
        assert!(inbox.resolved(&json!("other")).unwrap()["question"].is_null());
        assert!(inbox.take("studio", "live", 5).is_none());
    }

    #[test]
    fn reject_sensitive_invalid_stale_and_cross_thread_requests() {
        let inbox = Inbox::default();
        let mut msg = packet(json!(12));
        assert!(inbox.request(&msg, "paper", "live").is_err());
        assert!(inbox.request(&msg, "studio", "old").is_err());
        msg["params"]["questions"][1]["isSecret"] = json!(true);
        assert!(inbox.request(&msg, "studio", "live").is_err());
        msg["params"]["questions"][1]["isSecret"] = json!(false);
        msg["params"]["questions"][1]["id"] = json!("color");
        assert!(inbox.request(&msg, "studio", "live").is_err());
        msg["params"]["questions"][1]["id"] = json!("other");
        msg["params"]["questions"][1]["question"] = json!("x".repeat(80000));
        assert!(inbox.request(&msg, "studio", "live").is_err());
        let msg = packet(json!(12));
        let step = inbox.request(&msg, "studio", "live").unwrap().unwrap();
        let mut reply = json!({"request":step["question"]["request"],"answers":{"color":"Blue","name":"x".repeat(4097)}});
        assert!(inbox.answer(&reply).is_err());
        reply["answers"]["name"] = json!("test");
        reply["answers"]["unknown"] = json!("extra");
        assert!(inbox.answer(&reply).is_err());
        reply["answers"].as_object_mut().unwrap().remove("unknown");
        inbox.clear();
        assert!(inbox.answer(&reply).is_err());
    }

    #[test]
    fn async_messages_steer_only_the_existing_turn() {
        let inbox = Inbox::default();
        let mut item = json!({"id":"note1","type":"agentMessage","text":"Question?",
            "questions":[{"title":"Choice?","options":["Yes","No"]}]});
        assert!(inbox.message(&item).is_none());
        item["delivery"] = json!("async");
        let step = inbox.message(&item).unwrap();
        let q = &step["question"];
        let key = q["questions"][0]["id"].as_str().unwrap();
        let reply = json!({"request":q["request"],"answers":{key:"Later"}});
        assert!(inbox.answer(&reply).is_ok());
        let (rpc, next) = inbox.take("paper", "still-live", 9).unwrap();
        assert_eq!(rpc["id"], 9);
        assert_eq!(rpc["method"], "turn/steer");
        assert_eq!(rpc["params"]["threadId"], "paper");
        assert_eq!(rpc["params"]["expectedTurnId"], "still-live");
        assert_eq!(rpc["params"]["input"][0]["text"], "Later");
        assert!(next["question"].is_null());
        assert!(!next.to_string().contains("Later"));
    }
}
