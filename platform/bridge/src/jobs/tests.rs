//! Native job submission and worker protocol regression tests.

use super::*;

/// Joins the only test worker so its updates can be checked through the public poll method.
fn finish_job(queue: &mut Jobs) -> Value {
    queue.workers.pop().unwrap().1.join().unwrap();
    queue.poll()
}

#[test]
fn printer_suggestions_use_the_original_job_and_complete_phase() {
    let mut queue = Jobs::default();
    let started = queue.start(Path::new(""), "printer_suggestions".into(), Value::Null).unwrap();
    let printers = crate::plugins::snapmaker::printer::known();

    assert_eq!(
        finish_job(&mut queue),
        json!([{
            "id":started["id"], "job":"printer_suggestions", "phase":"complete",
            "data":{"printers":printers},
        }]),
    );
}

#[test]
fn delegated_file_commands_keep_their_wire_names() {
    let mut queue = Jobs::default();
    let root = tempfile::tempdir().unwrap();
    let started = queue.start(root.path(), "recover".into(), json!({"known":[]})).unwrap();

    assert_eq!(
        finish_job(&mut queue),
        json!([{"id":started["id"],"job":"recover","phase":"complete","data":{"items":[]}}]),
    );
}

#[test]
fn delegated_plugin_commands_reach_the_plugin_before_the_file_dispatcher() {
    let mut queue = Jobs::default();
    let root = tempfile::tempdir().unwrap();
    let started = queue.start(root.path(), "meeting_art".into(), Value::Null).unwrap();

    assert_eq!(
        finish_job(&mut queue),
        json!([{
            "id":started["id"], "job":"meeting_art", "phase":"failed",
            "data":{"error":"Choose a valid SVG, PNG, JPEG or WebP image."},
        }]),
    );
}

#[test]
fn unrecognized_operations_are_reported_as_worker_failures() {
    let mut queue = Jobs::default();
    let started = queue.start(Path::new(""), "unrecognized_job".into(), Value::Null).unwrap();

    assert_eq!(
        finish_job(&mut queue),
        json!([{
            "id":started["id"], "job":"unrecognized_job", "phase":"failed",
            "data":{"error":"Unrecognized operation."},
        }]),
    );
}

#[test]
#[cfg(windows)]
fn unavailable_claude_turns_report_a_worker_failure_on_windows() {
    let mut queue = Jobs::default();
    let root = tempfile::tempdir().unwrap();
    let started = queue.start(root.path(), "claude".into(), Value::Null).unwrap();

    assert_eq!(
        finish_job(&mut queue),
        json!([{
            "id":started["id"], "job":"claude", "phase":"failed",
            "data":{"error":"Unrecognized operation."},
        }]),
    );
}

#[test]
fn progress_updates_keep_the_same_envelope_as_their_result() {
    let mut queue = Jobs::default();

    let started = queue
        .submit(Path::new(""), "example".into(), None, |context, _| {

            context.progress(json!({"processed":1}));
            Ok(json!({"processed":2}))

        })
        .unwrap();

    assert_eq!(
        finish_job(&mut queue),
        json!([
            {"id":started["id"],"job":"example","phase":"progress","data":{"processed":1}},
            {"id":started["id"],"job":"example","phase":"complete","data":{"processed":2}},
        ]),
    );
}

#[test]
fn a_page_crop_requires_a_complete_rgb_rectangle_and_a_safe_png_name() {
    let mut queue = Jobs::default();

    for (name, dimensions, length) in [
        ("photo.png", [0, 3], 0),
        ("photo.png", [3, -1], 9),
        ("photo.png", [i32::MAX, i32::MAX], 0),
        ("photo.png", [5, 5], 74),
        ("photo.png", [5, 5], 76),
        ("../photo.png", [2, 1], 6),
        ("photo.html", [2, 1], 6),
        ("C:/photo.png", [2, 1], 6),
    ] {
        assert!(queue.print_photo(Path::new(""), name.into(), dimensions, &vec![0; length]).is_err());
    }

    assert!(queue.workers.is_empty());
}

/// Builds a synthetic project scope for tests independent of an installed agent.
fn scope(path: &str, edit: bool, identifier: &str) -> Turn {
    Turn {
        project: path.into(),
        edit,
        thread: (!identifier.is_empty()).then(|| identifier.into()),
    }
}

#[test]
fn concurrent_questions_use_distinct_tickets_even_with_identical_server_ids() {
    let mut jobs = Jobs::default();
    let root = Path::new("");
    let mut replies = Vec::new();

    for key in ["paper", "studio"] {

        // A synthetic worker is independent of Codex installation or login.
        let job = jobs
            .submit(root, "codex".into(), Some(scope(key, false, key)), |context, _| {

                while !context.cancelled() {
                    thread::sleep(std::time::Duration::from_millis(1));
                }

                Ok(Value::Null)

            })
            .unwrap();

        let inbox = jobs.workers.last().unwrap().0.inbox.as_ref().unwrap();

        let data = inbox
            .request(
                &json!({
                    "id":0,"method":"item/tool/requestUserInput",
                    "params":{"threadId":key,"turnId":"live","questions":[{"id":"choice","question":"Which one?"}]}
                }),
                key,
                "live",
            )
            .unwrap()
            .unwrap();

        replies.push(json!({"id":job["id"],"request":data["question"]["request"],"answers":{"choice":"first"}}));

    }

    assert_ne!(replies[0]["request"], replies[1]["request"]);

    let mut other = replies[0].clone();

    other["id"] = replies[1]["id"].clone();

    let answer = |queue: &mut Jobs, arguments: &Value| queue.start(root, "codex_answer".to_string(), arguments.clone());

    assert!(answer(&mut jobs, &other).is_err());

    assert_eq!(answer(&mut jobs, &replies[0]).unwrap(), json!({"accepted":true}));

    assert!(answer(&mut jobs, &replies[0]).is_err());

    assert_eq!(jobs.next_identifier, 3);

    jobs.cancel(replies[1]["id"].as_u64().unwrap());

    assert!(answer(&mut jobs, &replies[1]).is_err());

    assert_eq!(jobs.next_identifier, 3);
}

#[test]
fn parallel_turns_separate_paths_and_resumed_threads() {
    let bay = scope("work/bay", true, "chat-A");

    for directory in ["work/bay-client", "other/work/bay", "study"] {

        let sibling = scope(directory, true, "chat-B");

        assert!(bay.ensure_compatible(&sibling).is_ok());
        assert!(sibling.ensure_compatible(&bay).is_ok());
        assert!(scope(directory, false, "chat-A").ensure_compatible(&bay).is_err());

    }

    for directory in ["work", "work/bay", "work/bay/lib"] {

        let other = scope(directory, false, "");

        assert!(bay.ensure_compatible(&other).is_err());
        assert!(other.ensure_compatible(&bay).is_err());
        assert!(other.ensure_compatible(&scope(r"C:\work\bay", false, "")).is_ok());

    }
}

#[test]
fn project_identity_resolves_dot_components_and_case() {
    let here = std::env::current_dir().unwrap();
    let project = Turn::from_wire(&here, &json!({"project":here,"thread":"","edit":true})).unwrap();
    let alias = here.join("src").join("..");
    let same_project = Turn::from_wire(&here, &json!({"project":alias})).unwrap();

    assert_eq!(project.project, same_project.project);
    assert_eq!(same_project.thread, None);

    assert!(same_project.ensure_compatible(&project).is_err());
    assert!(Turn::from_wire(&here, &json!({"project":"src","thread":"abc"})).is_err());
}
