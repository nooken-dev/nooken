//! Resolve an explicit selection of island files for the host. The browser
//! page never gets IPC or a list of the player's assets. Windows negotiates the
//! target of the user's drop or paste, just as for a drag out of File Explorer.
use crate::files;
use serde_json::{Value, json};
use std::collections::HashSet;
use std::path::{Path, PathBuf};
#[cfg(windows)]
use windows::Win32::{
    System::{
        Com::IDataObject,
        Ole::{
            DROPEFFECT_COPY, OleFlushClipboard, OleInitialize, OleSetClipboard, OleUninitialize,
        },
    },
    UI::Shell::{
        BHID_DataObject, Common::ITEMIDLIST, ILCreateFromPathW, ILFree,
        SHCreateShellItemArrayFromIDLists, SHDoDragDrop,
    },
};
#[cfg(windows)]
use windows::core::HSTRING;

const MAX_FILES: usize = 32;
fn selection(root: &Path, raw: &str) -> Result<Vec<PathBuf>, String> {
    let ids: Vec<String> = serde_json::from_str(raw).map_err(|_| "Invalid file selection.")?;
    if !(1..=MAX_FILES).contains(&ids.len()) {
        return Err(format!("Choose between 1 and {MAX_FILES} files."));
    }
    let base = root.canonicalize().map_err(|_| "Can't find your island.")?;
    let mut seen = HashSet::new();
    let mut paths = Vec::with_capacity(ids.len());
    for id in ids {
        if !seen.insert(id.to_ascii_lowercase()) {
            return Err("One of these files is selected twice.".into());
        }
        let p = files::file_path(root, &id)?;
        let expected = base
            .join("Objects")
            .join(id)
            .join("content")
            .join(p.file_name().ok_or("No filename.")?);
        if p.canonicalize().ok().as_ref() != Some(&expected) {
            return Err("Only regular files in the island store can go on the tray.".into());
        }
        paths.push(p);
    }
    Ok(paths)
}

#[cfg(windows)]
struct Apartment;
#[cfg(windows)]
impl Drop for Apartment {
    fn drop(&mut self) {
        // SAFETY: created only after OleInitialize succeeds, on this thread.
        unsafe { OleUninitialize() }
    }
}

#[cfg(windows)]
struct Item(*mut ITEMIDLIST);
#[cfg(windows)]
impl Drop for Item {
    fn drop(&mut self) {
        // SAFETY: Item uniquely owns one non-null PIDL from ILCreateFromPathW.
        unsafe { ILFree(Some(self.0)) }
    }
}

#[cfg(windows)]
fn with_files<T>(
    paths: &[PathBuf],
    f: impl FnOnce(&IDataObject) -> Result<T, String>,
) -> Result<T, String> {
    // SAFETY: OLE is balanced on the calling thread on every return path. No
    // COM reference escapes to another thread, and PIDLs live through binding.
    unsafe {
        OleInitialize(None).map_err(|e| format!("Windows drag and drop is unavailable. {e}"))?;
        let _apartment = Apartment;
        let mut items = Vec::with_capacity(paths.len());
        for path in paths {
            let pidl = ILCreateFromPathW(&HSTRING::from(path.as_os_str()));
            if pidl.is_null() {
                return Err("Windows couldn't open one of those files. Try Copy path.".into());
            }
            items.push(Item(pidl));
        }
        let ids = items.iter().map(|i| i.0.cast_const()).collect::<Vec<_>>();
        let array = SHCreateShellItemArrayFromIDLists(&ids).map_err(|e| e.to_string())?;
        let files: IDataObject = array
            .BindToHandler(None, &BHID_DataObject)
            .map_err(|e| e.to_string())?;
        f(&files)
    }
}

pub(crate) fn send(root: &Path, mode: &str, raw: &str) -> Result<Value, String> {
    let paths = selection(root, raw)?;
    if mode == "path" {
        let names = if paths.len() == 1 {
            paths[0].to_string_lossy().to_string()
        } else {
            paths
                .iter()
                .map(|p| format!("\"{}\"", p.display()))
                .collect::<Vec<_>>()
                .join(" ")
        };
        return Ok(json!({"path":names}));
    }
    #[cfg(not(windows))]
    return Err("Use Copy path or Export to save a copy on Linux.".into());
    #[cfg(windows)]
    with_files(&paths, |files| {
        match mode {
            "copy" => {
                // SAFETY: the data object is valid through the OLE flush. Keep
                // the clipboard independent of this process after it exits.
                unsafe {
                    OleSetClipboard(files).map_err(|_| "Clipboard busy. Try again.")?;
                    OleFlushClipboard().map_err(|_| "Couldn't finish copying these files.")?;
                }
                Ok(json!({"count":paths.len()}))
            }
            "drag" => {
                // SAFETY: the object lives through this synchronous drag. Windows
                // supplies the default drop source. Moving an original is never offered.
                let effect = unsafe { SHDoDragDrop(None, files, None, DROPEFFECT_COPY) }
                    .map_err(|e| e.to_string())?;
                Ok(json!({"dropped":effect == DROPEFFECT_COPY}))
            }
            #[cfg(debug_assertions)]
            "probe" => Ok(json!({"files":inspect(files)?})),
            _ => Err("Choose Copy files, Drag, or Copy path.".into()),
        }
    })
}

#[cfg(all(windows, any(test, debug_assertions)))]
fn inspect(files: &IDataObject) -> Result<Vec<PathBuf>, String> {
    use windows::Win32::{
        System::{
            Com::{DVASPECT_CONTENT, FORMATETC, TYMED_HGLOBAL},
            Ole::{CF_HDROP, ReleaseStgMedium},
        },
        UI::Shell::{DragQueryFileW, HDROP},
    };
    let format = FORMATETC {
        cfFormat: CF_HDROP.0,
        dwAspect: DVASPECT_CONTENT.0,
        lindex: -1,
        tymed: TYMED_HGLOBAL.0 as u32,
        ..Default::default()
    };
    // SAFETY: HGLOBAL requested specifically for CF_HDROP. Windows returns
    // UTF-16 lengths excluding the null. Release the medium exactly once.
    unsafe {
        let mut medium = files.GetData(&format).map_err(|e| e.to_string())?;
        let drop = HDROP(medium.u.hGlobal.0);
        let mut paths = vec![];
        for i in 0..DragQueryFileW(drop, u32::MAX, None) {
            let mut buf = vec![0; DragQueryFileW(drop, i, None) as usize + 1];
            let n = DragQueryFileW(drop, i, Some(&mut buf)) as usize;
            paths.push(PathBuf::from(String::from_utf16_lossy(&buf[..n])));
        }
        ReleaseStgMedium(&mut medium);
        Ok(paths)
    }
}

#[cfg(all(windows, test))]
mod tests {
    use super::*;
    use std::fs;

    fn install(root: &Path, name: &str) -> String {
        let id = uuid::Uuid::new_v4().simple().to_string();
        let dir = root.join("Objects").join(&id);
        fs::create_dir_all(dir.join("content")).unwrap();
        fs::write(
            dir.join("object.json"),
            json!({"filename":name}).to_string(),
        )
        .unwrap();
        fs::write(dir.join("content").join(name), name).unwrap();
        id
    }
    #[test]
    fn mixed_folders_reach_windows_as_real_files_without_touching_the_clipboard() {
        let tmp = tempfile::tempdir().unwrap();
        let r = tmp.path();
        let a = install(r, "read me.txt");
        let b = install(r, "港湾.png");
        let c = install(r, "read me.txt");
        for ids in [json!([a]), json!([b, a, c])] {
            let paths = selection(r, &ids.to_string()).unwrap();
            let list = with_files(&paths, inspect).unwrap();
            assert_eq!(list, paths);
            for p in list {
                assert_eq!(
                    fs::read_to_string(&p).unwrap(),
                    p.file_name().unwrap().to_string_lossy()
                );
            }
        }
        let res = send(r, "path", &json!([a, b]).to_string()).unwrap();
        assert!(res["path"].as_str().unwrap().contains("read me.txt\" \""));
    }

    #[test]
    fn no_unselected_paths_deleted_files_duplicates_empty_or_mass_selection() {
        let tmp = tempfile::tempdir().unwrap();
        let r = tmp.path();
        let id = install(r, "read me.txt");
        for args in [
            json!([]),
            json!(["../../other"]),
            json!([id, id]),
            json!([id, id.to_uppercase()]),
            json!(vec![&id; 33]),
            json!({"path":"C:/Windows"}),
        ] {
            assert!(selection(r, &args.to_string()).is_err());
        }
        fs::remove_file(files::file_path(r, &id).unwrap()).unwrap();
        assert!(selection(r, &json!([id]).to_string()).is_err());
    }
}
