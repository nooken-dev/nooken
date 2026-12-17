//! Local login accounts only. Passwords are handled exclusively by passwd
//! in the native terminal. The job queue can only read the account list.
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{collections::HashSet, fs, io::ErrorKind, path::Path};

const SUDO: &str = "/usr/bin/sudo";
const PASSWD: &str = "/usr/bin/passwd";
const INVALID: &str = "Invalid account request.";
const ADMIN: &str = "Only a local administrator can make this change.";
const UNAVAILABLE: &str = "Sign in with a local desktop account to manage users.";
const CHANGED: &str = "This account changed. Refresh the list and choose it again.";

#[derive(Deserialize)]
#[serde(tag = "action", rename_all = "snake_case", deny_unknown_fields)]
enum Change<'a> {
    Password {
        username: &'a str,
        uid: u32,
    },
    Name {
        username: &'a str,
        uid: u32,
        full_name: &'a str,
    },
    Add {
        username: &'a str,
        full_name: &'a str,
    },
}

#[derive(Serialize)]
struct User {
    username: String,
    uid: u32,
    full_name: String,
    current: bool,
    admin: bool,
}

struct Accounts {
    users: Vec<User>,
    reserved: HashSet<String>,
}

pub(crate) fn run(args: &Value) -> Result<Value, String> {
    if args != &json!({"action":"status"}) {
        return Err(INVALID.into());
    }
    let accounts = Accounts::read(Path::new("/"))?;
    Ok(json!({"available":true, "users":accounts.users}))
}

pub(crate) fn privileged(args: &Value) -> Result<Vec<String>, String> {
    prepare(args, Path::new("/"))
}

fn prepare(args: &Value, root: &Path) -> Result<Vec<String>, String> {
    let change = Change::deserialize(args).map_err(|_| INVALID)?;
    // Refresh the caller, target and group memberships at the last possible
    // point. Never accept a caller ID or role from the game.
    let accounts = Accounts::read(root)?;
    let target = |username: &str, uid| {
        accounts
            .users
            .iter()
            .find(|u| u.username == username && u.uid == uid)
            .ok_or(CHANGED)
    };
    if let Change::Password { username, uid } = change
        && target(username, uid)?.current
    {
        return Ok(vec![PASSWD.into()]);
    }
    if !accounts.users.iter().any(|u| u.current && u.admin) {
        return Err(ADMIN.into());
    }
    match change {
        Change::Password { username, .. } => {
            Ok([SUDO, PASSWD, "--", username].map(String::from).into())
        }
        Change::Name {
            username,
            uid,
            full_name,
        } => {
            target(username, uid)?;
            validate_name(full_name)?;
            Ok([SUDO, "/usr/bin/chfn", "-f", full_name, "--", username]
                .map(String::from)
                .into())
        }
        Change::Add {
            username,
            full_name,
        } => {
            if username.len() > 32
                || !username.starts_with(|c: char| c.is_ascii_lowercase())
                || !username
                    .bytes()
                    .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b"_-".contains(&b))
            {
                return Err("Start with a lowercase letter and use up to 32 letters, digits, dashes or underscores.".into());
            }
            let home = format!("home/{username}");
            // Refuse old homes (including dangling symlinks) and stale group
            // memberships that the new login would otherwise inherit.
            if accounts.reserved.contains(username)
                || matches!(username, "root" | "nobody" | "wheel" | "sudo")
                || !fs::symlink_metadata(root.join(&home))
                    .is_err_and(|e| e.kind() == ErrorKind::NotFound)
            {
                return Err("This username is already in use or reserved. Choose another.".into());
            }
            // Private primary group, no supplementary groups or password.
            // Setting the password is a separate, interactive action.
            let home = format!("/{home}");
            let mut argv = vec![
                SUDO,
                "/usr/bin/useradd",
                "--create-home",
                "--home-dir",
                &home,
                "--user-group",
                "--groups=",
                "--shell",
                "/bin/bash",
            ];
            if !full_name.is_empty() {
                validate_name(full_name)?;
                argv.extend(["--comment", full_name]);
            }
            argv.extend(["--", username]);
            Ok(argv.into_iter().map(String::from).collect())
        }
    }
}

fn validate_name(name: &str) -> Result<(), String> {
    if name.len() > 128
        || name.trim() != name
        || !name.starts_with(char::is_alphanumeric)
        || !name
            .chars()
            .all(|c| c.is_alphanumeric() || " .-'’·".contains(c))
    {
        return Err(
            "Use a short name with letters, digits, spaces, dots, apostrophes or dashes.".into(),
        );
    }
    Ok(())
}

impl Accounts {
    fn read(root: &Path) -> Result<Self, String> {
        let read = |path| {
            fs::read_to_string(root.join(path)).map_err(|_| "Could not read local accounts.")
        };
        let status = read("proc/self/status")?;
        let mut ids = status
            .lines()
            .find_map(|l| l.strip_prefix("Uid:"))
            .ok_or(UNAVAILABLE)?
            .split_whitespace();
        let caller = ids.next().ok_or(UNAVAILABLE)?;
        if ids.next() != Some(caller) {
            return Err(UNAVAILABLE.into());
        }
        let caller = caller.parse::<u32>().map_err(|_| UNAVAILABLE)?;
        let mut reserved = HashSet::new();
        let groups = read("etc/group")?;
        let mut admin_gids = HashSet::new();
        let mut admins = HashSet::new();
        for row in groups.lines() {
            let fields: Vec<_> = row.split(':').collect();
            let [name, _, gid, members] = fields.as_slice() else {
                continue;
            };
            reserved.insert(name.to_string());
            reserved.extend(members.split(',').map(String::from));
            if matches!(*name, "wheel" | "sudo") {
                admin_gids.insert(*gid);
                admins.extend(members.split(','));
            }
        }
        let mut users = Vec::new();
        let mut seen_names = HashSet::new();
        let mut seen_ids = HashSet::new();
        let passwd = read("etc/passwd")?;
        for row in passwd.lines() {
            let fields: Vec<_> = row.split(':').collect();
            let [name, _, uid, gid, gecos, home, shell] = fields.as_slice() else {
                continue;
            };
            reserved.insert(name.to_string());
            let Ok(uid) = uid.parse::<u32>() else {
                continue;
            };
            if !seen_names.insert(*name) || !seen_ids.insert(uid) {
                return Err("Local accounts have duplicate names or IDs.".into());
            }
            // Arch's regular user range excludes system, dynamic and nobody
            // identities. Also omit service homes and disabled login shells.
            if !(1000..=60000).contains(&uid)
                || !gid.parse::<u32>().is_ok_and(|id| id > 0)
                || !home.starts_with("/home/")
                || !shell.starts_with('/')
                || matches!(
                    shell.rsplit('/').next(),
                    Some("nologin" | "false" | "true" | "sync")
                )
                || matches!(*name, "root" | "nobody")
                || !name.starts_with(|c: char| c.is_ascii_alphabetic() || c == '_')
                || !name
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b"._-".contains(&b))
            {
                continue;
            }
            users.push(User {
                username: name.to_string(),
                uid,
                full_name: gecos.split(',').next().unwrap_or_default().trim().into(),
                current: caller == uid,
                admin: admin_gids.contains(gid) || admins.contains(name),
            });
        }
        users.sort_by_key(|u| (!u.current, u.uid));
        if !users.first().is_some_and(|u| u.current) {
            return Err(UNAVAILABLE.into());
        }
        Ok(Self { users, reserved })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const PASSWD_FILE: &str = "\
root:x:0:0:root:/root:/bin/bash
daemon:x:10:10:service:/home/daemon:/bin/bash
worker:x:1500:1500:worker:/var/lib/worker:/bin/bash
blocked:x:1501:1501:blocked:/home/blocked:/usr/bin/nologin
nobody:x:65534:65534:nobody:/:/bin/false
bob:x:1001:1001:Bob Brown,Room,Phone:/home/bob:/bin/bash
alice:x:1000:1000:Alice:/home/alice:/usr/bin/fish
pat:x:1100:27::/home/pat:/bin/sh
";

    fn fixture(uid: u32) -> tempfile::TempDir {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        for sub in ["proc/self", "etc", "home"] {
            fs::create_dir_all(root.join(sub)).unwrap();
        }
        fs::write(root.join("etc/passwd"), PASSWD_FILE).unwrap();
        fs::write(
            root.join("etc/group"),
            "wheel:x:998:alice,former\nsudo:x:27:\n",
        )
        .unwrap();
        fs::write(
            root.join("proc/self/status"),
            format!("Uid:\t{uid}\t{uid}\t{uid}\t{uid}\n"),
        )
        .unwrap();
        dir
    }

    #[test]
    fn lists_human_logins_current_first_and_omits_private_fields() {
        let dir = fixture(1001);
        let accounts = Accounts::read(dir.path()).unwrap();
        assert_eq!(
            json!(accounts.users),
            json!([
                {"username":"bob","full_name":"Bob Brown","uid":1001,"current":true,"admin":false},
                {"username":"alice","full_name":"Alice","uid":1000,"current":false,"admin":true},
                {"username":"pat","full_name":"","uid":1100,"current":false,"admin":true}
            ])
        );
    }

    #[test]
    fn passwords_are_interactive_and_never_parameters() {
        let dir = fixture(1001);
        let root = dir.path();
        let own = json!({"action":"password", "username":"bob", "uid":1001});
        let other = json!({"action":"password", "username":"alice", "uid":1000});
        assert_eq!(prepare(&own, root).unwrap(), [PASSWD]);
        assert_eq!(prepare(&other, root).unwrap_err(), ADMIN);
        assert_eq!(
            prepare(
                &json!({"action":"add","username":"new","full_name":""}),
                root
            )
            .unwrap_err(),
            ADMIN
        );
        let admin = fixture(1000);
        assert_eq!(
            prepare(&own, admin.path()).unwrap(),
            [SUDO, PASSWD, "--", "bob"]
        );
        assert_eq!(prepare(&other, admin.path()).unwrap(), [PASSWD]);
        assert!(run(&other).is_err());
        for extra in ["password", "admin", "command"] {
            let mut invalid = own.clone();
            invalid[extra] = json!("ignored");
            assert!(prepare(&invalid, admin.path()).is_err());
        }
    }

    #[test]
    fn rechecks_local_identity_and_permissions_on_every_change() {
        let dir = fixture(1000);
        let root = dir.path();
        let mut change =
            json!({"action":"name","username":"bob","uid":1001,"full_name":"李 O’Neill"});
        assert_eq!(
            prepare(&change, root).unwrap(),
            [SUDO, "/usr/bin/chfn", "-f", "李 O’Neill", "--", "bob"]
        );
        fs::write(root.join("etc/group"), "wheel:x:998:").unwrap();
        assert_eq!(prepare(&change, root).unwrap_err(), ADMIN);
        fs::write(root.join("etc/group"), "wheel:x:998:alice").unwrap();
        fs::write(
            root.join("etc/passwd"),
            PASSWD_FILE.replace("bob:x:1001:", "bob:x:1020:"),
        )
        .unwrap();
        assert_eq!(prepare(&change, root).unwrap_err(), CHANGED);
        for (name, uid) in [
            ("root", 0),
            ("daemon", 10),
            ("blocked", 1501),
            ("-l", 1000),
            ("ldap", 1008),
        ] {
            change["username"] = json!(name);
            change["uid"] = json!(uid);
            assert!(prepare(&change, root).is_err());
            assert!(
                prepare(
                    &json!({"action":"password","username":name,"uid":uid}),
                    root
                )
                .is_err()
            );
        }
        assert!(prepare(&change, fixture(0).path()).is_err());
    }

    #[test]
    fn creates_only_standard_accounts_with_a_fresh_home() {
        let dir = fixture(1000);
        let root = dir.path();
        let add = |username, full_name| {
            prepare(
                &json!({"action":"add", "username":username, "full_name":full_name}),
                root,
            )
        };
        assert_eq!(
            add("jane-2", "Jane Doe").unwrap(),
            [
                SUDO,
                "/usr/bin/useradd",
                "--create-home",
                "--home-dir",
                "/home/jane-2",
                "--user-group",
                "--groups=",
                "--shell",
                "/bin/bash",
                "--comment",
                "Jane Doe",
                "--",
                "jane-2"
            ]
        );
        let unnamed = add("jane_doe", "").unwrap();
        assert!(!unnamed.iter().any(|arg| arg == "--comment"));
        assert_eq!(unnamed.last().unwrap(), "jane_doe");
        fs::create_dir(root.join("home/existing")).unwrap();
        std::os::unix::fs::symlink("missing", root.join("home/stale")).unwrap();
        for name in [
            "", "--root", "../user", "1", "a:b", "wheel", "root", "daemon", "former", "existing",
            "stale", "bob",
        ] {
            assert!(add(name, "").is_err());
        }
        for name in [
            "-f",
            "a,b",
            "a:b",
            "a\nb",
            "a\0b",
            "$(test)",
            "a; echo test",
        ] {
            assert!(add("jane", name).is_err());
        }
        for action in ["status", "delete", "admin", "lock", "unlock"] {
            assert!(prepare(&json!({"action":action}), root).is_err());
        }
    }
}
