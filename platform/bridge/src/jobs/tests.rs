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
fn progress_updates_keep_the_same_envelope_as_their_result() {
    let mut queue = Jobs::default();

    let started = queue
        .submit(Path::new(""), "example".into(), |context, _| {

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

#[test]
fn retired_chat_jobs_do_not_start_a_harness() {
    let mut queue = Jobs::default();
    for name in ["codex", "claude", "models", "claude_sessions", "claude_history", "codex_answer"] {
        let started = queue.start(Path::new(""), name.into(), Value::Null).unwrap();
        assert_eq!(
            finish_job(&mut queue),
            json!([{
                "id":started["id"], "job":name, "phase":"failed",
                "data":{"error":"Unrecognized operation."},
            }]),
        );
    }
}
