use super::*;
use std::io::{Read, Write};

const PLUGIN_ID: &str = "milewski.nooken-snapmaker-u1-plugin";

fn release() -> Release {
    Release::for_plugin("snapmaker-u1", PLUGIN_ID).unwrap()
}

#[test]
fn port_check_does_not_interrupt_an_unrelated_listener() {
    let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
    let port = listener.local_addr().unwrap().port();

    assert_eq!(check_port(port), Err(OCCUPIED.into()));

    let _client = std::net::TcpStream::connect((Ipv4Addr::LOCALHOST, port)).unwrap();
    let _connection = listener.accept().unwrap();
}

#[test]
fn listener_cannot_be_attributed_to_an_unrelated_child() {
    let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
    let port = listener.local_addr().unwrap().port();
    let mut child = Command::new("/bin/sleep").arg("60").spawn().unwrap();

    assert!(owns_listener(std::process::id(), port));
    assert!(!owns_listener(child.id(), port));

    child.kill().unwrap();
    child.wait().unwrap();
}

#[test]
fn only_the_fixed_arguments_and_private_environment_are_configured() {
    let fixture = tempfile::tempfile().unwrap();
    let profile = tempfile::tempdir().unwrap();
    let command = command(&fixture, profile.path());
    let args: Vec<_> = command.get_args().collect();
    let data = profile.path().as_os_str();

    assert_eq!(args, ["--port".as_ref(), "37462".as_ref(), "--data-dir".as_ref(), data]);
    assert_eq!(command.get_current_dir(), Some(profile.path()));

    let environment: Vec<_> = command.get_envs().collect();

    assert_eq!(
        environment,
        [("HOME".as_ref(), Some(data)), ("XDG_CONFIG_HOME".as_ref(), Some(data))]
    );
}

#[test]
fn stopping_or_dropping_only_reaps_the_owned_child() {
    let mut unrelated = Command::new("/bin/sleep").arg("60").spawn().unwrap();

    for explicit_stop in [true, false] {

        let companion = Companion::default();
        let child = Command::new("/bin/sleep").arg("60").spawn().unwrap();
        let child_directory = format!("/proc/{}", child.id());

        *lock(&companion.session) = Some(Session {
            token: Arc::new(()),
            release: release(),
            phase: Phase::Running(OwnedChild(child)),
        });

        assert!(Path::new(&child_directory).exists());

        if explicit_stop {

            assert!(companion.stop("someone-else").is_err());
            assert!(Path::new(&child_directory).exists());

            assert_eq!(companion.stop(PLUGIN_ID).unwrap()["status"], "stopped");

        }

        drop(companion);

        assert!(!Path::new(&child_directory).exists());
        assert!(unrelated.try_wait().unwrap().is_none());

    }

    unrelated.kill().unwrap();
    unrelated.wait().unwrap();
}

#[test]
fn stopped_start_cannot_take_over_a_new_session() {
    let companion = Companion::default();
    let token = Arc::new(());

    let start = Start {
        session: companion.session.clone(),
        token: token.clone(),
    };

    *lock(&companion.session) = Some(Session {
        token,
        release: release(),
        phase: Phase::Preparing,
    });

    companion.stop(PLUGIN_ID).unwrap();

    let replacement = Arc::new(());

    *lock(&companion.session) = Some(Session {
        token: replacement.clone(),
        release: release(),
        phase: Phase::Preparing,
    });

    let job = Context::isolated();

    assert!(start.active(&job, &mut lock(&companion.session)).is_err());

    drop(start);

    let session = lock(&companion.session);

    assert!(Arc::ptr_eq(&session.as_ref().unwrap().token, &replacement));
}

#[test]
fn readiness_requires_the_pinned_identity_but_accepts_an_unpaired_companion() {
    for (companion, version, state, expected) in [
        ("snapmaker-u1", release().version(), "unpaired", true),
        ("snapmaker-u1", release().version(), "ready", true),
        ("snapmaker-u1", "0.0.0", "ready", false),
        ("another-companion", release().version(), "ready", false),
        ("snapmaker-u1", release().version(), "unknown", false),
    ] {

        let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
        let endpoint = format!("http://{}/status", listener.local_addr().unwrap());
        let response = json!({"companion":companion,"companion_version":version,"state":state}).to_string();

        let server = thread::spawn(move || {

            let (mut connection, _) = listener.accept().unwrap();
            let mut request = [0; 1024];
            let count = connection.read(&mut request).unwrap();

            assert!(request[..count].starts_with(b"GET /status HTTP/1.1"));

            write!(
                connection,
                "HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{response}",
                response.len()
            )
            .unwrap();

        });

        assert_eq!(ready(&readiness_agent(), &endpoint, release()), expected);

        server.join().unwrap();

    }
}
