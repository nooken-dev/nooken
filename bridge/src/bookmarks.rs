//! Read a user-chosen Netscape bookmarks export as data, never as a web page.
//! No scripts, favicons, local files or non-web URLs are loaded.
use crate::{save, web::is_http};
use quick_xml::escape::{escape, unescape};
use regex::Regex;
use serde_json::{Value, json};
use std::{
    collections::HashSet,
    fs::{self, File},
    io::{Read, Write},
    path::Path,
};
use uuid::Uuid;
const LIMIT: usize = 12_000;
const MAX_BYTES: u64 = 64 * 1024 * 1024;

fn clean(s: &str, n: usize) -> String {
    let s = s.replace("&nbsp;", " ");
    unescape(&s)
        .unwrap_or_else(|_| s.as_str().into())
        .trim()
        .chars()
        .filter(|c| !c.is_control())
        .take(n)
        .collect()
}
fn parse(source: &str) -> Result<Value, String> {
    let tags = Regex::new(r"(?is)<(a|h3)\b([^>]*)>([^<]*)</(?:a|h3)\s*>|<(/?)dl\b[^>]*>")
        .map_err(|e| e.to_string())?;
    let href = Regex::new(r#"(?i)(?:^|\s)href\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#)
        .map_err(|e| e.to_string())?;
    let mut heading = String::new();
    let mut folders = vec![];
    let mut names = HashSet::new();
    let mut list = vec![];
    let mut skipped = 0usize;
    for tag in tags.captures_iter(source) {
        if let Some(closing) = tag.get(4) {
            if closing.as_str() == "/" {
                folders.pop();
            } else if folders.len() < 24 {
                folders.push(std::mem::take(&mut heading));
            } else {
                return Err("Too many nested collections.".into());
            }
            continue;
        }
        if tag[1].eq_ignore_ascii_case("h3") {
            heading = clean(&tag[3], 84);
            continue;
        }
        let Some(captures) = href.captures(&tag[2]) else {
            skipped += 1;
            continue;
        };
        let raw = captures
            .iter()
            .skip(1)
            .flatten()
            .next()
            .map(|v| v.as_str())
            .unwrap_or("");
        let link = clean(raw, 8193);
        if link.len() > 8192 || !is_http(&link) {
            skipped += 1;
            continue;
        }
        let url = url::Url::parse(&link)
            .map_err(|e| e.to_string())?
            .to_string();
        if !names.insert(url.clone()) {
            skipped += 1;
            continue;
        }
        let mut title = clean(&tag[3], 168);
        if title.is_empty() {
            title = url.chars().take(90).collect()
        }
        let folder = folders
            .iter()
            .filter(|s| !s.is_empty())
            .cloned()
            .collect::<Vec<_>>()
            .join(" / ");
        list.push(json!({"url":url,"title":title,"folder":folder}));
        if list.len() > LIMIT {
            return Err("Import up to 12,000 favorites at a time.".into());
        }
    }
    if list.is_empty() {
        return Err("No HTTP or HTTPS bookmarks in this file.".into());
    }
    Ok(json!({"entries":list,"skipped":skipped}))
}

fn format_html(items: &[Value]) -> Result<String, String> {
    let mut rows: Vec<_> = items
        .iter()
        .filter_map(|o| {
            let link = o["url"].as_str().filter(|s| is_http(s))?;
            let title = o["title"].as_str().unwrap_or(link);
            let folder = o["folder"].as_str().unwrap_or("");
            Some((folder, title, link))
        })
        .collect();
    if rows.is_empty() {
        return Err("There are no favorites to export.".into());
    }
    rows.sort_by_key(|r| r.0);
    let mut doc="<!DOCTYPE NETSCAPE-Bookmark-file-1>\n<META HTTP-EQUIV=\"Content-Type\" CONTENT=\"text/html; charset=UTF-8\">\n<TITLE>Puffin Bay</TITLE>\n<H1>Puffin Bay</H1>\n<DL><p>\n".to_owned();
    let mut opened: Vec<&str> = vec![];
    for (collection, title, link) in rows {
        let next: Vec<_> = collection
            .split(" / ")
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .take(22)
            .collect();
        let common = opened.iter().zip(&next).take_while(|(a, b)| a == b).count();
        for _ in common..opened.len() {
            doc.push_str("</DL><p>\n")
        }
        for name in &next[common..] {
            doc.push_str(&format!("<DT><H3>{}</H3>\n<DL><p>\n", escape(*name)));
        }
        opened = next;
        doc.push_str(&format!(
            "<DT><A HREF=\"{}\">{}</A>\n",
            escape(link),
            escape(title)
        ));
    }
    for _ in 0..=opened.len() {
        doc.push_str("</DL><p>\n")
    }
    Ok(doc)
}

pub(crate) fn execute(args: &Value) -> Result<Value, String> {
    let path = Path::new(args["path"].as_str().ok_or("Choose a bookmarks file.")?);
    if !path.is_absolute()
        || !path
            .extension()
            .and_then(|s| s.to_str())
            .is_some_and(|s| s.eq_ignore_ascii_case("html") || s.eq_ignore_ascii_case("htm"))
    {
        return Err("Choose a bookmarks HTML file.".into());
    }
    if let Some(items) = args["items"].as_array() {
        if path.try_exists().map_err(|e| e.to_string())? {
            return Err("Choose a new filename for your export.".into());
        }
        let html = format_html(items)?;
        let temp = path.with_extension(format!("{}.tmp", Uuid::new_v4()));
        let mut file = File::create_new(&temp).map_err(|e| e.to_string())?;
        let result = (|| {
            file.write_all(html.as_bytes())
                .and_then(|()| file.sync_all())
                .map_err(|e| e.to_string())?;
            drop(file);
            save::publish_new(&temp, path)?;
            Ok(json!({"saved":true}))
        })();
        if result.is_err() {
            let _ = fs::remove_file(temp);
        }
        result
    } else {
        let input = File::open(path).map_err(|e| e.to_string())?;
        let mut buffer = vec![];
        input
            .take(MAX_BYTES + 1)
            .read_to_end(&mut buffer)
            .map_err(|e| e.to_string())?;
        if buffer.len() as u64 > MAX_BYTES {
            return Err("Choose a bookmarks export under 64 MB.".into());
        }
        parse(&String::from_utf8_lossy(&buffer))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn collection_roundtrip() {
        let test = r#"<!DOCTYPE NETSCAPE-Bookmark-file-1>
<DL><p>
<DT><H3 ADD_DATE="123456">Studio &amp; desk</H3>
<DL><p><DT><A href="https://example.com/?a=1&amp;b=two" ICON="data:">Surf &#38; Sun</A>
<DT><A HREF='javascript:window.close()'>Script</A><DT><A HREF="file:///c:/book.txt">Local</A>
<DT><H3>工作</H3><DL><p><DT><A HREF='http://localhost:8080'>Notes &lt;in&gt; tea</A></DL><p></DL>
<DT><A HREF="http://localhost:8080">Again</A></DL>"#;
        let parsed = parse(test).unwrap();
        assert_eq!(parsed["skipped"], 3);
        assert_eq!(parsed["entries"][0]["folder"], "Studio & desk");
        assert_eq!(parsed["entries"][0]["title"], "Surf & Sun");
        assert_eq!(
            parsed["entries"][0]["url"],
            "https://example.com/?a=1&b=two"
        );
        assert_eq!(parsed["entries"][1]["folder"], "Studio & desk / 工作");
        let mut items = parsed["entries"].as_array().unwrap().clone();
        items.push(json!({"url":"https://example.net/","title":"</a><script>no</script>"}));
        let html = format_html(&items).unwrap();
        assert!(!html.contains("<script>"));
        assert_eq!(
            parse(&html).unwrap()["entries"].as_array().unwrap().len(),
            3
        );
    }
    #[test]
    fn export_is_create_only() {
        let temp = tempfile::tempdir().unwrap();
        let path = temp.path().join("bookmarks.html");
        let args = json!({"path":path,"items":[{"url":"https://example.org","title":"Source"}]});
        execute(&args).unwrap();
        assert!(execute(&args).is_err());
        assert_eq!(
            execute(&json!({"path":path})).unwrap()["entries"][0]["title"],
            "Source"
        );
        assert!(parse("<A HREF='file:///c:/test'>No</A>").is_err());
    }
}
