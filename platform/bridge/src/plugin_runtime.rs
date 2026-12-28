use godot::prelude::*;
use serde_json::json;
use std::collections::VecDeque;
use std::sync::mpsc::{self, Receiver, SyncSender, TryRecvError};

use std::sync::{
    Arc,
    atomic::{AtomicBool, Ordering},
};

use std::thread::{self, JoinHandle};
use wasmi::{Config, EnforcedLimits, Engine, Instance, Module, Store, StoreLimitsBuilder, TrapCode};

const MODULE_BYTES: usize = 1024 * 1024;
const MESSAGE_BYTES: usize = 16 * 1024;
const MEMORY_BYTES: usize = 8 * 1024 * 1024;
const EVENT_FUEL: u64 = 500_000;
const REQUEST_LIMIT: usize = 4;
const CACHED_MODULES: usize = 8;

#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct NookenPluginRuntime {
    worker: Option<Worker>,
}

#[godot_api]
impl NookenPluginRuntime {
    #[func]
    fn submit(&mut self, request_id: i64, module: PackedByteArray, event_json: GString) -> bool {
        if module.len() > MODULE_BYTES || event_json.len() > MESSAGE_BYTES {
            return false;
        }

        let event = event_json.to_string();

        if event.len() > MESSAGE_BYTES {
            return false;
        }

        if self.worker.is_none() {
            self.worker = Worker::start();
        }

        self.worker
            .as_mut()
            .is_some_and(|worker| worker.submit(request_id, module.as_slice(), event))
    }

    #[func]
    fn poll(&mut self) -> GString {
        let Some(worker) = &mut self.worker else {
            return GString::new();
        };

        match worker.poll() {
            Ok(Some(reply)) => GString::from(reply.as_str()),
            Ok(None) => GString::new(),

            Err(()) => {

                self.worker = None;
                GString::new()

            }
        }
    }

    // Bundled extensions can read a small, static contribution at activation.
    #[func]
    fn describe_bundled(&self, module: PackedByteArray, event_json: GString) -> GString {
        let event = event_json.to_string();

        if module.len() > MODULE_BYTES || event.len() > MESSAGE_BYTES {
            return GString::new();
        }

        match Runtime::new().run(module.as_slice(), &event) {
            Ok(output) => GString::from(output.as_str()),

            Err(error) => {

                godot_warn!("Bundled plugin contribution: {error}");

                GString::new()

            }
        }
    }

    #[func]
    fn shutdown(&mut self) {
        self.worker = None;
    }
}

struct Request {
    id: i64,
    module: Vec<u8>,
    event: String,
}

struct Worker {
    requests: Option<SyncSender<Request>>,
    replies: Receiver<String>,
    pending: VecDeque<i64>,
    stopped: Arc<AtomicBool>,
    thread: Option<JoinHandle<()>>,
}

impl Worker {
    fn start() -> Option<Self> {
        let (requests, work) = mpsc::sync_channel::<Request>(REQUEST_LIMIT);
        let (done, replies) = mpsc::sync_channel(REQUEST_LIMIT);
        let stopped = Arc::new(AtomicBool::new(false));
        let shutdown = stopped.clone();

        let thread = thread::Builder::new()
            .name("nooken-plugin".into())
            .spawn(move || {

                let mut runtime = Runtime::new();

                while let Ok(request) = work.recv() {

                    if shutdown.load(Ordering::Relaxed) {
                        break;
                    }

                    let result = runtime.run(&request.module, &request.event);

                    if done.try_send(reply(request.id, result)).is_err() {
                        break;
                    }

                }

            })
            .ok()?;

        Some(Self {
            requests: Some(requests),
            replies,
            pending: VecDeque::new(),
            stopped,
            thread: Some(thread),
        })
    }

    fn submit(&mut self, id: i64, module: &[u8], event: String) -> bool {
        // The cap includes work already finished but still waiting to be polled.
        if self.pending.len() >= REQUEST_LIMIT {
            return false;
        }

        let Some(requests) = &self.requests else {
            return false;
        };

        if requests
            .try_send(Request {
                id,
                module: module.to_vec(),
                event,
            })
            .is_err()
        {
            return false;
        }

        self.pending.push_back(id);
        true
    }

    fn poll(&mut self) -> Result<Option<String>, ()> {
        match self.replies.try_recv() {
            Ok(response) => {

                self.pending.pop_front();
                Ok(Some(response))

            }

            Err(TryRecvError::Empty) => Ok(None),
            Err(TryRecvError::Disconnected) => self
                .pending
                .pop_front()
                .map(|id| Some(reply(id, Err("The plugin worker stopped."))))
                .ok_or(()),
        }
    }
}

impl Drop for Worker {
    fn drop(&mut self) {
        // Let the running invocation finish before Godot unloads the bridge.
        // Closing the request channel wakes an idle worker.
        self.stopped.store(true, Ordering::Relaxed);
        drop(self.requests.take());

        if let Some(thread) = self.thread.take() {
            let _ = thread.join();
        }
    }
}

fn reply(id: i64, result: Result<String, &'static str>) -> String {
    match result {
        Ok(output) => json!({ "id": id, "output": output }),
        Err(error) => json!({ "id": id, "error": error }),
    }
    .to_string()
}

struct Runtime {
    engine: Engine,
    modules: VecDeque<(blake3::Hash, Module)>,
}

impl Runtime {
    fn new() -> Self {
        let mut config = Config::default();

        config
            .consume_fuel(true)
            .enforced_limits(EnforcedLimits::strict())
            .allow_start_fn(false)
            .ignore_custom_sections(true)
            .set_max_recursion_depth(256);

        Self {
            engine: Engine::new(&config),
            modules: VecDeque::new(),
        }
    }

    fn module(&mut self, bytes: &[u8]) -> Result<Module, &'static str> {
        let key = blake3::hash(bytes);

        if let Some(index) = self.modules.iter().position(|(hash, _)| *hash == key)
            && let Some(entry) = self.modules.remove(index)
        {

            let module = entry.1.clone();

            self.modules.push_back(entry);
            return Ok(module);

        }

        let module = Module::new(&self.engine, bytes).map_err(|_| "The plugin has invalid or unsupported WebAssembly.")?;

        if module.imports().next().is_some() {
            return Err("The plugin cannot import host functions or resources.");
        }

        if self.modules.len() == CACHED_MODULES {
            self.modules.pop_front();
        }

        self.modules.push_back((key, module.clone()));
        Ok(module)
    }

    fn run(&mut self, bytes: &[u8], event: &str) -> Result<String, &'static str> {
        let module = self.module(bytes)?;
        let limits = StoreLimitsBuilder::new()
            .memory_size(MEMORY_BYTES)
            .memories(1)
            .table_elements(4096)
            .tables(1)
            .instances(1)
            .build();
        let mut store = Store::new(&self.engine, limits);

        store.limiter(|limits| limits);
        store.set_fuel(EVENT_FUEL).map_err(trap_message)?;

        let instance = Instance::new(&mut store, &module, &[]).map_err(|_| "The plugin could not start within its resource limits.")?;
        let memory = instance.get_memory(&store, "memory").ok_or("The plugin must export memory.")?;
        let alloc = instance
            .get_typed_func::<i32, i32>(&store, "nooken_alloc")
            .map_err(|_| "The plugin must export nooken_alloc(i32) -> i32.")?;
        let handle = instance
            .get_typed_func::<(i32, i32), i64>(&store, "nooken_event")
            .map_err(|_| "The plugin must export nooken_event(i32, i32) -> i64.")?;
        let len = event.len() as i32;
        let ptr = alloc.call(&mut store, len).map_err(trap_message)?;

        memory
            .write(&mut store, ptr as u32 as usize, event.as_bytes())
            .map_err(|_| "The plugin returned an invalid event buffer.")?;

        let packed = handle.call(&mut store, (ptr, len)).map_err(trap_message)? as u64;

        if packed == 0 {
            return Ok(String::new());
        }

        let len = packed as u32 as usize;

        if len == 0 || len > MESSAGE_BYTES {
            return Err("The plugin reply must contain 1 to 16,384 bytes.");
        }

        let ptr = (packed >> u32::BITS) as usize;
        let bytes = memory
            .data(&store)
            .get(ptr..ptr.saturating_add(len))
            .ok_or("The plugin returned an invalid reply buffer.")?;

        String::from_utf8(bytes.to_vec()).map_err(|_| "The plugin reply must be UTF-8.")
    }
}

fn trap_message(error: wasmi::Error) -> &'static str {
    if error.as_trap_code() == Some(TrapCode::OutOfFuel) {
        "The plugin exceeded its work limit."
    } else {
        "The plugin stopped while handling its event."
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{Duration, Instant};

    fn module(handler: &str) -> Vec<u8> {
        wat::parse_str(format!(
            r#"(module
                (memory (export "memory") 1)
                (func (export "nooken_alloc") (param i32) (result i32) (i32.const 128))
                (func (export "nooken_event") (param i32 i32) (result i64) {handler}))"#
        ))
        .unwrap()
    }

    const ECHO: &str = "(i64.or
        (i64.shl (i64.extend_i32_u (local.get 0)) (i64.const 32))
        (i64.extend_i32_u (local.get 1)))";

    #[test]
    fn christmas_builder_contribution_fits_the_guest_budget() {
        let guest = include_bytes!("../../../plugins/plugins/christmas/godot/builder.wasm");
        let event = r#"{"event":"enabled","data":{},"api":1}"#;
        let result = Runtime::new()
            .run(guest, event)
            .expect("Christmas guest must fit the runtime budget");
        let reply: serde_json::Value = serde_json::from_str(&result).unwrap();
        let layouts = reply["builder_collection"]["layouts"].as_array().unwrap();

        assert_eq!(layouts.len(), 3);
        assert_eq!(layouts[0]["id"], "christmas_square");
    }

    #[test]
    fn exchanges_utf8_and_reuses_compiled_module() {
        let mut runtime = Runtime::new();
        let wasm = module(ECHO);

        for input in [r#"{"name":"湾"}"#, r#"{"event":"enable"}"#] {
            assert_eq!(runtime.run(&wasm, input), Ok(input.into()));
        }

        assert_eq!(runtime.modules.len(), 1);
        assert_eq!(runtime.run(&module("(i64.const 0)"), "{}"), Ok(String::new()));
    }

    #[test]
    fn enforces_import_memory_and_reply_limits() {
        let mut runtime = Runtime::new();
        let import = wat::parse_str(r#"(module (import "other" "name" (func)))"#).unwrap();

        assert!(runtime.run(&import, "{}").unwrap_err().contains("import"));

        let memory = wat::parse_str(r#"(module (memory (export "memory") 129))"#).unwrap();

        assert!(runtime.run(&memory, "{}").unwrap_err().contains("limits"));

        for (result, error) in [("16385", "16,384"), ("0x10000_00000002", "buffer")] {

            let wasm = module(&format!("(i64.const {result})"));

            assert!(runtime.run(&wasm, "{}").unwrap_err().contains(error));

        }
    }

    #[test]
    fn worker_limits_pending_jobs_and_keeps_serving_after_fuel_trap() {
        let mut worker = Worker::start().unwrap();
        let looping = module("(loop (br 0)) (i64.const 0)");
        let healthy = module(ECHO);

        assert!(worker.submit(1, &looping, "{}".into()));

        for id in 2..=REQUEST_LIMIT as i64 {
            assert!(worker.submit(id, &healthy, "{}".into()));
        }

        assert!(!worker.submit(5, &healthy, "{}".into()));

        let deadline = Instant::now() + Duration::from_secs(5);

        for id in 1..=REQUEST_LIMIT as i64 {

            let response = loop {

                if let Some(response) = worker.poll().unwrap() {
                    break response;
                }

                assert!(Instant::now() < deadline, "plugin worker timed out");

                thread::sleep(Duration::from_millis(1));

            };

            let result: serde_json::Value = serde_json::from_str(&response).unwrap();

            assert_eq!(result["id"], id);

            if id == 1 {
                assert_eq!(result["error"], "The plugin exceeded its work limit.");
            } else {
                assert_eq!(result["output"], "{}");
            }

        }
    }
}
