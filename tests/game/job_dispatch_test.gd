extends SceneTree
## Drive the main-thread dispatcher with deterministic frames and controlled worker replies.
const Jobs := preload("res://runtime/services.gd")
const STEP := 1.0 / 120.0


class Worker:
    var polls := 0
    var next_id := 0
    var events := []
    var busy := false

    func start(job: String, body: String) -> String:
        if busy: return JSON.stringify({"busy":true, "error":"All native workers are still occupied"})
        next_id += 1
        if job == "ready":
            events.append({"id":next_id, "job":job, "phase":"complete", "data":JSON.parse_string(body)})
        return JSON.stringify({"id":next_id})

    func cancel(id: int) -> void:
        events.append({"id":id, "job":"slow", "phase":"failed", "data":{"error":"cancelled"}})

    func poll() -> String:
        polls += 1
        var batch := JSON.stringify(events)
        events.clear()
        return batch


var checks := 0
var failures := 0


func _initialize() -> void:
    job_dispatch()
    quiet_worker()
    regular_deadline()
    saturated_worker()
    delivery_queue()
    print("QA checks ", checks, " issues ", failures)
    quit(1 if failures else 0)


func check(condition: bool, message: String) -> void:
    checks += 1
    if condition:
        print("PASS ", message)
    else:
        failures += 1
        printerr("FAIL ", message)


func job_dispatch() -> void:
    var jobs := Jobs.new()
    var worker := Worker.new()
    jobs.db = {"native":worker}
    var replies := []
    jobs._process(STEP)
    check(worker.polls == 0, "An idle service never calls the bridge")
    jobs.request("ready", {"value":"one"}, func(first):
        replies.append(first.value)
        jobs.request("ready", {"value":"two"}, func(second): replies.append(second.value)))
    jobs._process(STEP)
    check(replies == ["one"] and worker.polls == 1, "Drain one batch even when a callback submits more ready work")
    jobs._process(STEP)
    check(replies == ["one", "two"] and jobs.callbacks.is_empty(), "Deliver the next ready job on the next frame")
    jobs.free()


# End immediately after an empty poll, independent of how many frames fit in a poll interval.
func quiet_period(jobs: Jobs) -> void:
    for i in 120: jobs._process(STEP)
    jobs._process(0.1)


func quiet_worker() -> void:
    var jobs := Jobs.new()
    var worker := Worker.new()
    jobs.db = {"native":worker}
    var replies := []
    var slow := jobs.request("slow", {}, func(result): replies.append(result.error),
        func(update): replies.append(update.status))
    quiet_period(jobs)
    check(worker.polls > 1 and worker.polls <= 30, "A quiet pending job keeps polling at a reduced rate")
    jobs.watch(worker.start("ready", '{"value":"offer"}'), func(result): replies.append(result.value))
    jobs._process(STEP)
    check(replies == ["offer"], "Newly watched work bypasses the quiet job's delay")
    quiet_period(jobs)
    worker.events.append({"id":slow, "job":"slow", "phase":"progress", "data":{"status":"started"}})
    for i in 8: jobs._process(STEP)
    check(replies == ["offer", "started"], "A quiet worker can report progress without another submission")
    quiet_period(jobs)
    worker.events.append({"id":slow, "job":"slow", "phase":"progress", "data":{"status":"copying"}})
    jobs.cancel(slow)
    check(jobs.callbacks.has(slow), "Cooperative cancellation waits for the terminal event")
    jobs._process(STEP)
    check(replies == ["offer", "started", "copying", "cancelled"] and jobs.callbacks.is_empty(),
        "Dispatch progress and cancellation in arrival order and retire the ticket")
    var before := worker.polls
    quiet_period(jobs)
    check(worker.polls == before, "Retired jobs leave no background polling")
    jobs.free()


func regular_deadline() -> void:
    var jobs := Jobs.new()
    var worker := Worker.new()
    jobs.db = {"native":worker}
    var replies := []
    var id := jobs.request("slow", {}, func(_result): replies.append("ready"))
    # Empty early checks at 0, 16.7 and 33.3 ms must not move the 50 ms check.
    for i in 3: jobs._process(1. / 60.)
    worker.events.append({"id":id, "phase":"complete", "data":{}})
    jobs._process(1. / 60.)
    check(replies == ["ready"], "Extra empty polls preserve the regular worker deadline")
    jobs.free()


func saturated_worker() -> void:
    var jobs := Jobs.new()
    var worker := Worker.new()
    jobs.db = {"native":worker}
    for i in 16: jobs.request("slow", {}, Callable())
    jobs.new_note("Waiting.txt")
    jobs._process(STEP)
    check(worker.next_id == 16 and jobs.deliveries.size() == 1 and not jobs.delivering,
        "Leave the import queued while all worker slots are occupied")
    # The worker can publish its last event before its thread exits.
    worker.busy = true
    worker.events.append({"id":1, "phase":"complete", "data":{}})
    jobs._process(STEP)
    check(not jobs.delivering and jobs.active_transfer.is_empty() and jobs.deliveries.size() == 1,
        "Wait for native admission even after the callback retires")
    worker.busy = false
    jobs._process(STEP)
    check(worker.next_id == 17 and jobs.delivering and jobs.active_transfer == "Waiting.txt",
        "A worker completion admits the waiting import once")
    jobs.free()


func delivery_queue() -> void:
    var jobs := Jobs.new()
    var worker := Worker.new()
    jobs.db = {"native":worker}
    jobs.request("slow", {}, Callable())
    quiet_period(jobs)
    jobs.new_note("First.txt")
    jobs.queue_import(PackedStringArray(["Second.txt"]))
    jobs._process(STEP)
    check(jobs.delivering and jobs.active_transfer == "First.txt" and jobs.deliveries.size() == 1,
        "Begin one queued delivery even while another job is quiet")
    jobs._process(STEP) # No reply yet.
    var ticket := worker.next_id
    worker.events.append({"id":ticket, "job":"import", "phase":"progress", "data":{"bytes":1, "total":2}})
    jobs._process(STEP)
    check(jobs.active_transfer.begins_with("50%") and jobs.deliveries.size() == 1,
        "A single empty poll does not delay import progress or start a second copy")
    worker.events.append({"id":ticket, "job":"import", "phase":"failed", "data":{"error":"Unwritable"}})
    jobs._process(STEP)
    check(jobs.delivering and jobs.active_transfer == "Second.txt" and jobs.deliveries.is_empty(),
        "A terminal response advances the queue exactly once")
    jobs.free()
