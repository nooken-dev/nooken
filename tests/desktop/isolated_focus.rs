//! Exercise focus on a fresh Win32 desktop without switching the input desktop.
//! The launcher owns the desktop. Its child and all four fixtures inherit it.
use std::env;
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

use uuid::Uuid;
use windows::Win32::Foundation::{GENERIC_ALL, HANDLE, WAIT_OBJECT_0};
use windows::Win32::System::JobObjects::{
    AssignProcessToJobObject, CreateJobObjectW, JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE, JOBOBJECT_EXTENDED_LIMIT_INFORMATION,
    JobObjectExtendedLimitInformation, SetInformationJobObject,
};
use windows::Win32::System::StationsAndDesktops::{
    CreateDesktopW, DESKTOP_CONTROL_FLAGS, GetThreadDesktop, GetUserObjectInformationW, UOI_IO, UOI_NAME,
};
use windows::Win32::System::Threading::{
    CREATE_NO_WINDOW, CREATE_SUSPENDED, CreateProcessW, GetCurrentThreadId, GetExitCodeProcess, PROCESS_INFORMATION, ResumeThread,
    STARTUPINFOW, TerminateProcess, WaitForSingleObject,
};
use windows::core::{BOOL, HSTRING, Owned, PCWSTR, PWSTR};

/// Verify the actual thread desktop before touching any windows.
pub(super) fn private_name() -> String {
    let mut name = [0_u16; 256];
    let mut interactive = BOOL::default();
    // SAFETY: The thread owns the borrowed handle. The size is in bytes.
    unsafe {
        let handle = GetThreadDesktop(GetCurrentThreadId()).unwrap();
        GetUserObjectInformationW(
            HANDLE(handle.0),
            UOI_IO,
            Some(std::ptr::from_mut(&mut interactive).cast()),
            size_of_val(&interactive) as u32,
            None,
        )
        .unwrap();
        assert!(!interactive.as_bool(), "Refusing to run on the input desktop");
        GetUserObjectInformationW(
            HANDLE(handle.0),
            UOI_NAME,
            Some(name.as_mut_ptr().cast()),
            size_of_val(&name) as u32,
            None,
        )
        .unwrap();
    }
    let end = name.iter().position(|&unit| unit == 0).unwrap();
    let name = String::from_utf16(&name[..end]).unwrap();
    let id = name.strip_prefix("PuffinLab").expect("Refusing to use an interactive desktop");
    assert!(id.len() == 32 && id.bytes().all(|b| b.is_ascii_hexdigit()));
    name
}

/// Resolve logs relative to the repository even when Cargo changes the working directory.
fn report(name: &str) -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../target/godot")
        .join(format!("{name}.log"))
}

/// Keep the worker and its fixtures in one job so timeouts and early exits
/// also close any descendants that did not finish their normal cleanup.
fn fixture_job() -> Owned<HANDLE> {
    let mut limits = JOBOBJECT_EXTENDED_LIMIT_INFORMATION::default();
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    // SAFETY: The job is private. The OS copies the initialized limits.
    unsafe {
        let job = Owned::new(CreateJobObjectW(None, None).unwrap());
        SetInformationJobObject(
            *job,
            JobObjectExtendedLimitInformation,
            std::ptr::from_ref(&limits).cast(),
            size_of_val(&limits) as u32,
        )
        .unwrap();
        job
    }
}

/// Start only the probe test on the new desktop. A missing or filtered test
/// cannot produce the expected completion record.
#[test]
#[ignore = "requires Node, Electron, Chrome, Edge and the Qt fixture on Windows"]
fn launch() {
    let name = format!("PuffinLab{}", Uuid::new_v4().simple());
    let log = report(&name);
    fs::create_dir_all(log.parent().unwrap()).unwrap();
    let exe = HSTRING::from(env::current_exe().unwrap().as_os_str());
    let mut desktop: Vec<_> = name.encode_utf16().chain([0]).collect();
    let startup = STARTUPINFOW {
        cb: size_of::<STARTUPINFOW>() as u32,
        lpDesktop: PWSTR(desktop.as_mut_ptr()),
        ..Default::default()
    };
    let mut args: Vec<_> = "probe --ignored --exact t3::presentation_test::isolated_focus::probes"
        .encode_utf16()
        .chain([0])
        .collect();
    let mut child = PROCESS_INFORMATION::default();
    let mut code = 1;
    // SAFETY: All UTF-16 buffers outlive the call. The OS transfers ownership
    // of the three handles. No parent handles are inherited by the child.
    unsafe {
        let _desktop = Owned::new(
            CreateDesktopW(
                &HSTRING::from(&name),
                PCWSTR::null(),
                None,
                DESKTOP_CONTROL_FLAGS::default(),
                GENERIC_ALL.0,
                None,
            )
            .unwrap(),
        );
        let job = fixture_job();
        CreateProcessW(
            &exe,
            Some(PWSTR(args.as_mut_ptr())),
            None,
            None,
            false,
            CREATE_NO_WINDOW | CREATE_SUSPENDED,
            None,
            PCWSTR::null(),
            &startup,
            &mut child,
        )
        .unwrap();
        let thread = Owned::new(child.hThread);
        let process = Owned::new(child.hProcess);
        if let Err(error) = AssignProcessToJobObject(*job, *process) {
            TerminateProcess(*process, 1).unwrap();
            panic!("Cannot isolate the focus worker: {error}");
        }
        assert_ne!(ResumeThread(*thread), u32::MAX);
        assert_eq!(WaitForSingleObject(*process, 300_000), WAIT_OBJECT_0, "See {}", log.display());
        GetExitCodeProcess(*process, &mut code).unwrap();
    }
    println!("Focus log {}", log.display());
    assert_eq!(code, 0);
    assert!(fs::read_to_string(log).unwrap().ends_with("All four windows restored.\n"));
}

/// Run the same presentation driver on each fixture. Save child output because
/// the worker deliberately has no console on the user's desktop.
#[test]
#[ignore = "worker started only by launch on a private Win32 desktop"]
fn probes() {
    let name = private_name();
    let mut log = fs::File::create_new(report(&name)).unwrap();
    for flag in ["--titlebar", "--chrome", "--edge", "--wechat"] {
        writeln!(log, "Testing {flag}").unwrap();
        let passed = Command::new("node")
            .current_dir(Path::new(env!("CARGO_MANIFEST_DIR")).join("../.."))
            .args(["tests/desktop/test-presentation.mjs", "--keys", flag])
            .env("CHILD_LAB_NAME", &name)
            .env("PUFFIN_QA_TEST_EXE", env::current_exe().unwrap())
            .stdin(Stdio::null())
            .stdout(log.try_clone().unwrap())
            .stderr(log.try_clone().unwrap())
            .status()
            .unwrap();
        assert!(passed.success(), "Focus probe failed for {flag}");
    }
    writeln!(log, "All four windows restored.").unwrap();
}
