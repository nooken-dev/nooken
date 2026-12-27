//! Translate a reviewed dependency list into an Ubuntu archive installation.
use serde_json::Value;
use std::{collections::HashMap, fs, os::unix::fs::MetadataExt, path::Path};

const SOURCES: &str = "/etc/apt/sources.list.d/ubuntu.sources";
const KEYRING: &str = "/usr/share/keyrings/ubuntu-archive-keyring.gpg";
const APT: &str = "/usr/bin/apt-get";
const SUDO: &str = "/usr/bin/sudo";
const UNAVAILABLE: &str =
    "A standard, signed Ubuntu archive is required to install the packages from Nooken.";

pub(super) fn prepare(request: &Value) -> Result<Vec<String>, String> {
    let packages = package_names(request).ok_or("Invalid Ubuntu package names.")?;
    let release = fs::read_to_string("/etc/os-release").map_err(|_| UNAVAILABLE)?;
    let fields: HashMap<_, _> = release
        .lines()
        .filter_map(|line| line.split_once('='))
        .collect();
    let codename = fields
        .get("VERSION_CODENAME")
        .unwrap_or(&"")
        .trim_matches('"');
    if fields.get("ID").map(|id| id.trim_matches('"')) != Some("ubuntu")
        || codename.is_empty()
        || !Path::new(SUDO).is_file()
        || !Path::new(APT).is_file()
        || !system_file(SOURCES)
        || !system_file(KEYRING)
        || !fs::read_to_string(SOURCES).is_ok_and(|sources| official_sources(&sources, codename))
    {
        return Err(UNAVAILABLE.into());
    }
    Ok(command(&packages))
}

fn package_names(request: &Value) -> Option<Vec<&str>> {
    let values = request.as_object()?;
    let packages = values.get("packages")?.as_array()?;
    if values.len() != 1 || !(1..=8).contains(&packages.len()) {
        return None;
    }
    let mut names = Vec::new();
    for item in packages {
        let name = item.as_str()?;
        let alphanumeric = |byte: u8| byte.is_ascii_lowercase() || byte.is_ascii_digit();
        if !(2..=64).contains(&name.len())
            || !alphanumeric(name.as_bytes()[0])
            || !alphanumeric(name.as_bytes()[name.len() - 1])
            || !name.bytes().all(|byte| alphanumeric(byte) || byte == b'-')
            || names.contains(&name)
        {
            return None;
        }
        names.push(name);
    }
    Some(names)
}

fn system_file(path: &str) -> bool {
    fs::metadata(path)
        .is_ok_and(|meta| meta.is_file() && meta.uid() == 0 && meta.mode() & 0o022 == 0)
}

fn official_sources(sources: &str, codename: &str) -> bool {
    let mut found = false;
    for section in sources.split("\n\n") {
        let mut fields = HashMap::new();
        for line in section.lines().map(str::trim_end) {
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            let Some((key, value)) = line.split_once(':') else {
                return false;
            };
            if !matches!(
                key,
                "Types" | "URIs" | "Suites" | "Components" | "Signed-By" | "Enabled"
            ) || fields.insert(key, value.trim()).is_some()
            {
                return false;
            }
        }
        if fields.is_empty() {
            continue;
        }
        if fields.get("Types") != Some(&"deb")
            || fields.get("Signed-By") != Some(&KEYRING)
            || fields.get("Enabled").is_some_and(|value| *value != "yes")
            || !words(&fields, "URIs", official_mirror)
            || !words(&fields, "Suites", |suite| {
                suite == codename
                    || suite.strip_prefix(codename).is_some_and(|suffix| {
                        matches!(suffix, "-updates" | "-security" | "-backports")
                    })
            })
            || !words(&fields, "Components", |component| {
                matches!(component, "main" | "restricted" | "universe" | "multiverse")
            })
        {
            return false;
        }
        found = true;
    }
    found
}

fn words(fields: &HashMap<&str, &str>, key: &str, valid: impl Fn(&str) -> bool) -> bool {
    fields
        .get(key)
        .is_some_and(|value| !value.is_empty() && value.split_whitespace().all(valid))
}

fn official_mirror(url: &str) -> bool {
    let Some(address) = url
        .strip_prefix("https://")
        .or_else(|| url.strip_prefix("http://"))
    else {
        return false;
    };
    let Some((host, path)) = address.trim_end_matches('/').split_once('/') else {
        return false;
    };
    if host == "ports.ubuntu.com" {
        return path == "ubuntu-ports";
    }
    let country_archive = host
        .strip_suffix(".archive.ubuntu.com")
        .is_some_and(|prefix| {
            prefix.len() == 2 && prefix.bytes().all(|byte| byte.is_ascii_lowercase())
        });
    path == "ubuntu"
        && (country_archive || matches!(host, "archive.ubuntu.com" | "security.ubuntu.com"))
}

fn command(packages: &[&str]) -> Vec<String> {
    [
        SUDO,
        "--",
        APT,
        "--no-install-recommends",
        "--no-remove",
        "-o",
        "Dir::Etc::sourcelist=/etc/apt/sources.list.d/ubuntu.sources",
        "-o",
        "Dir::Etc::sourceparts=-",
        "-o",
        "APT::Get::AllowUnauthenticated=false",
        "-o",
        "Acquire::AllowInsecureRepositories=false",
        "-o",
        "Acquire::AllowDowngradeToInsecureRepositories=false",
        "install",
        "--",
    ]
    .into_iter()
    .chain(packages.iter().copied())
    .map(str::to_owned)
    .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn rejects_options_and_package_expressions() {
        assert_eq!(
            package_names(&json!({"packages":["python3", "git"]})),
            Some(vec!["python3", "git"])
        );
        for name in [
            "--assume-yes",
            "git-",
            "git+",
            "git=latest",
            "git:amd64",
            "git\n",
            "./git.deb",
            "x.*",
        ] {
            assert!(
                package_names(&json!({"packages":[name]})).is_none(),
                "{name:?}"
            );
        }
        assert!(package_names(&json!({"packages":["git"], "script":"git"})).is_none());
    }

    #[test]
    fn checks_the_entire_repository_definition() {
        let body = format!(
            "Types: deb\nURIs: https://us.archive.ubuntu.com/ubuntu\nSuites: noble noble-updates\nComponents: main universe\nSigned-By: {KEYRING}\n"
        );
        assert!(official_sources(&body, "noble"));
        assert!(!official_sources(
            &body.replace("us.archive.ubuntu.com", "ubuntu.example.com"),
            "noble"
        ));
        assert!(!official_sources(
            &(body.clone() + "Trusted: yes\n"),
            "noble"
        ));
        assert!(!official_sources(
            &body.replace(KEYRING, "/tmp/keyring.gpg"),
            "noble"
        ));
        assert!(!official_sources(&body, "jammy"));
    }
}
