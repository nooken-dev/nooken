use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::path::Path;
use std::time::Duration;

const LSBLK: &str = "/usr/bin/lsblk";
const UDISKS: &str = "/usr/bin/udisksctl";
const POWERSHELL: &str = "/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe";
const SHORT: Duration = Duration::from_secs(3);
const WINDOWS_TIMEOUT: Duration = Duration::from_secs(6);
const MISSING: &str = "That USB drive is no longer available.";

#[derive(Serialize)]
struct Drive {
    id: String,
    label: String,
    detail: String,
    #[serde(skip)]
    location: Location,
}

enum Location {
    Linux {
        disk: String,
        device: String,
        mounts: Vec<String>,
    },
    Windows {
        root: String,
        serial: String,
    },
}

#[derive(Deserialize)]
struct BlockDevices {
    blockdevices: Vec<BlockDevice>,
}

#[derive(Deserialize)]
struct BlockDevice {
    path: String,
    #[serde(rename = "type")]
    kind: String,
    tran: Option<String>,
    rm: bool,
    fstype: Option<String>,
    label: Option<String>,
    uuid: Option<String>,
    mountpoints: Vec<Option<String>>,
    #[serde(default)]
    children: Vec<BlockDevice>,
}

impl BlockDevice {
    fn system_volume(&self) -> bool {
        self.mountpoints
            .iter()
            .flatten()
            .any(|path| matches!(path.as_str(), "/" | "/boot" | "/boot/efi" | "/home"))
            || self.children.iter().any(Self::system_volume)
    }

    fn collect(&self, disk: &str, drives: &mut Vec<Drive>) {
        if matches!(self.kind.as_str(), "disk" | "part")
            && self.path.starts_with("/dev/")
            && self.fstype.as_deref().is_some_and(|fs| {
                !matches!(
                    fs,
                    "" | "swap" | "crypto_LUKS" | "LVM2_member" | "linux_raid_member"
                )
            })
        {
            drives.push(Drive {
                id: format!("linux:{}:{}", self.path, self.uuid.as_deref().unwrap_or("")),
                label: drive_label(self.label.as_deref()),
                detail: self.path.clone(),
                location: Location::Linux {
                    disk: disk.into(),
                    device: self.path.clone(),
                    mounts: self.mountpoints.iter().flatten().cloned().collect(),
                },
            });
        }
        for child in &self.children {
            child.collect(disk, drives);
        }
    }
}

fn drive_label(label: Option<&str>) -> String {
    let name: String = label
        .unwrap_or_default()
        .chars()
        .filter(|ch| !ch.is_control())
        .collect();
    if name.trim().is_empty() {
        "USB drive".into()
    } else {
        name.trim().into()
    }
}

fn linux_drives() -> Result<Vec<Drive>, String> {
    let raw = crate::wireless::command(
        LSBLK,
        &[
            "--json",
            "--tree",
            "--output",
            "PATH,TYPE,TRAN,RM,FSTYPE,LABEL,UUID,MOUNTPOINTS",
        ],
        None,
        SHORT,
    )
    .map_err(|_| "Couldn’t read the Linux drives.")?;
    parse_linux(&raw)
}

fn parse_linux(raw: &str) -> Result<Vec<Drive>, String> {
    let data: BlockDevices =
        serde_json::from_str(raw).map_err(|_| "Couldn’t read the Linux drives.")?;
    let mut drives = Vec::new();
    for device in &data.blockdevices {
        if device.kind == "disk"
            && device.path.starts_with("/dev/")
            && (device.rm || device.tran.as_deref() == Some("usb"))
            && !device.system_volume()
        {
            device.collect(&device.path, &mut drives);
        }
    }
    Ok(drives)
}

// Disk bus type also covers USB SSDs that Windows reports as fixed drives.
// Use logical volumes to resolve their current drive letters and labels.
const WINDOWS_LIST: &str = r#"
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$ErrorActionPreference = 'Stop'
$usb = @(Get-Disk -ErrorAction SilentlyContinue | Where-Object BusType -eq 'USB' | ForEach-Object {
    Get-Partition -DiskNumber $_.Number -ErrorAction SilentlyContinue | Where-Object DriveLetter | ForEach-Object { "$($_.DriveLetter):" }
})
$volumes = @(Get-CimInstance Win32_LogicalDisk | Where-Object {
    $_.FileSystem -and ($_.DriveType -eq 2 -or $_.DeviceID -in $usb)
} | Select-Object DeviceID, VolumeName, VolumeSerialNumber)
ConvertTo-Json -InputObject $volumes -Compress
"#;

#[derive(Deserialize)]
#[serde(rename_all = "PascalCase")]
struct WindowsVolume {
    #[serde(rename = "DeviceID")]
    device: String,
    volume_name: Option<String>,
    volume_serial_number: Option<String>,
}

fn powershell(script: &str, timeout: Duration) -> Result<String, String> {
    crate::wireless::command(
        POWERSHELL,
        &[
            "-NoProfile",
            "-NonInteractive",
            "-WindowStyle",
            "Hidden",
            "-Command",
            script,
        ],
        None,
        timeout,
    )
    .map_err(|_| "Couldn’t reach the Windows drives.".into())
}

fn parse_windows(raw: &str) -> Result<Vec<Drive>, String> {
    let volumes: Vec<WindowsVolume> =
        serde_json::from_str(raw).map_err(|_| "Couldn’t read the Windows drives.")?;
    Ok(volumes
        .into_iter()
        .filter(|volume| matches!(volume.device.as_bytes(), [b'A'..=b'Z', b':']))
        .map(|volume| Drive {
            id: format!(
                "windows:{}:{}",
                volume.device,
                volume.volume_serial_number.as_deref().unwrap_or("")
            ),
            label: drive_label(volume.volume_name.as_deref()),
            location: Location::Windows {
                root: format!("{}\\", volume.device),
                serial: volume.volume_serial_number.unwrap_or_default(),
            },
            detail: volume.device,
        })
        .collect())
}

fn drives() -> Result<Vec<Drive>, String> {
    let mut drives = linux_drives()?;
    if (std::env::var_os("WSL_DISTRO_NAME").is_some() || std::env::var_os("WSL_INTEROP").is_some())
        && Path::new(POWERSHELL).is_file()
    {
        drives.extend(parse_windows(&powershell(WINDOWS_LIST, WINDOWS_TIMEOUT)?)?);
    }
    drives.sort_by(|a, b| a.id.cmp(&b.id));
    Ok(drives)
}

fn mounted_directory(mounts: &[String]) -> Option<Value> {
    mounts
        .iter()
        .find(|path| path.starts_with('/') && Path::new(path).is_dir())
        .map(|path| json!({"path":path}))
}

fn open_drive(drive: &Drive) -> Result<Value, String> {
    match &drive.location {
        Location::Linux { device, mounts, .. } => {
            if let Some(folder) = mounted_directory(mounts) {
                return Ok(folder);
            }
            if !Path::new(UDISKS).is_file() {
                return Err(
                    "Mount this drive from your desktop or install UDisks to open it here.".into(),
                );
            }
            let mount = crate::wireless::command(
                UDISKS,
                &["mount", "--no-user-interaction", "--block-device", device],
                None,
                Duration::from_secs(12),
            );
            // A desktop automounter can finish between the scan and the mount request.
            let folder = linux_drives().and_then(|drives| {
                drives
                    .into_iter()
                    .find(|mounted| mounted.id == drive.id)
                    .and_then(|mounted| match mounted.location {
                        Location::Linux { mounts, .. } => mounted_directory(&mounts),
                        Location::Windows { .. } => None,
                    })
                    .ok_or_else(|| MISSING.into())
            });
            if folder.is_err() && mount.is_err() {
                return Err(
                    "Couldn’t mount this drive. Check the drive and your system permissions."
                        .into(),
                );
            }
            folder
        }
        Location::Windows { root, .. } => open_windows(root),
    }
}

fn open_windows(root: &str) -> Result<Value, String> {
    let command = crate::wireless::command;
    if let Ok(path) = command("/usr/bin/wslpath", &["-u", root], None, SHORT) {
        let path = path.trim_end_matches(['\r', '\n']);
        if path.starts_with('/')
            && Path::new(path).is_dir()
            && command(
                "/usr/bin/findmnt",
                &["--noheadings", "--output", "SOURCE", "--mountpoint", path],
                None,
                SHORT,
            )
            .is_ok_and(|source| source.trim().eq_ignore_ascii_case(root))
        {
            return Ok(json!({"path":path}));
        }
    }

    // The root comes from a checked drive letter. Invoke the Windows folder
    // association for volumes that aren't mounted in the Linux filesystem.
    powershell(
        &format!("Start-Process -FilePath '{root}' -ErrorAction Stop"),
        WINDOWS_TIMEOUT,
    )
    .map_err(|_| "Couldn’t open this drive in Windows.")?;
    Ok(json!({"opened":true}))
}

fn eject_linux(
    disk: &str,
    drives: &[Drive],
    udisks: impl Fn(&str, &str) -> Result<(), &'static str>,
) -> Result<(), &'static str> {
    for drive in drives {
        if let Location::Linux {
            disk: owner,
            device,
            mounts,
        } = &drive.location
            && owner == disk
            && !mounts.is_empty()
        {
            udisks("unmount", device)?;
        }
    }
    udisks("power-off", disk)
}

fn eject_windows(root: &str, serial: &str) -> Result<(), &'static str> {
    if serial.is_empty() || !serial.bytes().all(|byte| byte.is_ascii_hexdigit()) {
        return Err("unavailable");
    }
    let script = include_str!("../scripts/desktop/eject_drive.ps1");
    let letter = root.trim_end_matches('\\');
    let command = format!("{script}\nInvoke-PuffinDriveEject '{letter}' '{serial}'");
    let reply = powershell(&command, Duration::from_secs(30)).map_err(|_| "failed")?;
    match reply.trim() {
        "ejected" => Ok(()),
        "missing" => Err("missing"),
        "unavailable" => Err("unavailable"),
        _ => Err("failed"),
    }
}

fn eject_drive(drive: &Drive, drives: &[Drive]) -> Result<(), &'static str> {
    match &drive.location {
        Location::Linux { disk, .. } => {
            if !Path::new(UDISKS).is_file() {
                return Err("unavailable");
            }
            eject_linux(disk, drives, |action, device| {
                crate::wireless::command(
                    UDISKS,
                    &[action, "--no-user-interaction", "--block-device", device],
                    None,
                    Duration::from_secs(30),
                )
                .map(|_| ())
                .map_err(|_| "failed")
            })
        }
        Location::Windows { root, serial } => eject_windows(root, serial),
    }
}

pub(crate) fn run(args: &Value) -> Result<Value, String> {
    match args["action"].as_str() {
        Some("list") => Ok(json!({"drives":drives()?})),
        Some(action @ ("open" | "eject")) => {
            let id = args["id"].as_str().ok_or(MISSING)?;
            let drives = drives()?;
            let drive = drives.iter().find(|drive| drive.id == id).ok_or(MISSING)?;
            if action == "open" {
                return open_drive(drive);
            }
            Ok(match eject_drive(drive, &drives) {
                Ok(()) => json!({"ejected":true}),
                Err(reason) => json!({"ejected":false,"reason":reason}),
            })
        }
        _ => Err("Unknown USB drive action.".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn finds_usb_filesystems_including_fixed_usb_disks() {
        let drives = parse_linux(
            r#"{"blockdevices":[
              {"path":"/dev/sda","type":"disk","tran":"sata","rm":false,"fstype":"ext4","mountpoints":[null]},
              {"path":"/dev/sdb","type":"disk","tran":"usb","rm":false,"mountpoints":[null],"children":[
                {"path":"/dev/sdb1","type":"part","rm":false,"fstype":"exfat","label":"Field notes","uuid":"1234",
                 "mountpoints":[null]},
                {"path":"/dev/sdb2","type":"part","rm":false,"fstype":"swap","mountpoints":[null]},
                {"path":"/dev/sdb3","type":"part","rm":false,"mountpoints":[null]}]},
              {"path":"/dev/sdc","type":"disk","rm":true,"fstype":"vfat","mountpoints":["/media/user/Tide pool"]},
              {"path":"/dev/sdd","type":"disk","tran":"usb","rm":true,"mountpoints":[null],"children":[
                {"path":"/dev/sdd1","type":"part","rm":true,"fstype":"ext4","mountpoints":["/"]},
                {"path":"/dev/sdd2","type":"part","rm":true,"fstype":"ext4","mountpoints":[null]}]}
            ]}"#,
        )
        .unwrap();
        assert_eq!(drives.len(), 2);
        assert_eq!(drives[0].id, "linux:/dev/sdb1:1234");
        assert_eq!(drives[0].label, "Field notes");
        assert_eq!(drives[1].label, "USB drive");
        assert!(
            matches!(&drives[1].location, Location::Linux { mounts, .. } if mounts == &["/media/user/Tide pool"])
        );
    }

    #[test]
    fn accepts_only_windows_drive_letters_and_keeps_the_volume_identity() {
        let drives = parse_windows(
            r#"[
                {"DeviceID":"E:","VolumeName":"Tide pool Ä","VolumeSerialNumber":"F011"},
                {"DeviceID":"F:","VolumeName":null,"VolumeSerialNumber":null},
                {"DeviceID":"\\\\network\\folder","VolumeName":"Share","VolumeSerialNumber":"F012"}
            ]"#,
        )
        .unwrap();
        assert_eq!(drives.len(), 2);
        assert_eq!(drives[0].id, "windows:E::F011");
        assert_eq!(drives[0].label, "Tide pool Ä");
        assert_eq!(drives[1].label, "USB drive");
        assert!(
            matches!(&drives[0].location, Location::Windows { root, serial } if root == "E:\\" && serial == "F011")
        );
    }

    #[test]
    fn eject_unmounts_only_the_selected_disk_and_stops_on_a_busy_volume() {
        use std::cell::RefCell;

        let drives = parse_linux(
            r#"{"blockdevices":[
              {"path":"/dev/sdb","type":"disk","tran":"usb","rm":false,"mountpoints":[null],"children":[
                {"path":"/dev/sdb1","type":"part","rm":false,"fstype":"exfat","mountpoints":["/media/notes"]},
                {"path":"/dev/sdb2","type":"part","rm":false,"fstype":"vfat","mountpoints":["/media/photos"]},
                {"path":"/dev/sdb3","type":"part","rm":false,"fstype":"vfat","mountpoints":[null]}]},
              {"path":"/dev/sdc","type":"disk","tran":"usb","rm":true,"fstype":"vfat","mountpoints":["/media/other"]}
            ]}"#,
        )
        .unwrap();
        let calls = RefCell::new(Vec::new());
        let remove = |busy| {
            eject_linux("/dev/sdb", &drives, |action, device| {
                calls.borrow_mut().push(format!("{action} {device}"));
                if busy && device == "/dev/sdb2" {
                    Err("failed")
                } else {
                    Ok(())
                }
            })
        };
        assert_eq!(remove(true), Err("failed"));
        assert_eq!(calls.take(), ["unmount /dev/sdb1", "unmount /dev/sdb2"]);
        assert_eq!(remove(false), Ok(()));
        assert_eq!(
            calls.take(),
            [
                "unmount /dev/sdb1",
                "unmount /dev/sdb2",
                "power-off /dev/sdb"
            ]
        );
    }
}
