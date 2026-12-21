//! Bounded UTF-8 table editing for imported island copies. Every cell stays
//! literal text. Save reuses the document editor's content hash, lock and
//! atomic writer. Unchanged fields retain their exact original spelling.
use crate::{files, jobs::Context};
use serde_json::{Value, json};

use std::{
    borrow::Cow,
    path::{Path, PathBuf},
};

type Result<T> = std::result::Result<T, String>;
const BYTES: usize = 8 * 1024 * 1024;
const ROWS: usize = 50_000;
const COLS: usize = 512;
const CELLS: usize = 250_000;
const FIELD: usize = 256 * 1024;
const LIMIT: &str = "Tables opens up to 50,000 rows, 512 columns and 250,000 cells. Try opening the text instead.";
const SIZE: &str = "This table is larger than 8 MiB.";
const CELL_SIZE: &str = "A cell is larger than 256 KiB.";
const INVALID: &str = "This table contains an invalid value.";
const MANAGED: &str = "Choose an island CSV or TSV copy.";
const BOM: &str = "\u{feff}";

struct Field<'s> {
    value: Cow<'s, str>,
    raw: &'s str,
}

struct Record<'s> {
    fields: Vec<Field<'s>>,
    end: &'s str,
}

struct Source<'s> {
    records: Vec<Record<'s>>,
    sep: u8,
    tab: bool,
    bom: bool,
    newline: &'s str,
    trailing: bool,
}

fn format_error(record: usize) -> String {
    format!("Check the quotes in row {record}. Open the text to correct this table.")
}

fn shape(row_count: usize, width: usize) -> Result<()> {
    if width == 0 || row_count == 0 || width > COLS || row_count > ROWS || width * row_count > CELLS {
        return Err(LIMIT.into());
    }

    Ok(())
}

// Skip title lines without separators, and ignore punctuation in quoted
// strings. A single-column CSV defaults to comma. TSV is always tab-delimited.
fn separator(text: &str) -> u8 {
    let mut counts = [0usize; 3];
    let mut quoted = false;

    for value in text.trim_start_matches(['\r', '\n']).bytes() {

        if value == b'"' {

            quoted = !quoted;
            continue;

        }

        if quoted {
            continue;
        }

        match value {
            b',' => counts[0] += 1,
            b';' => counts[1] += 1,
            b'\t' => counts[2] += 1,
            b'\n' | b'\r' if counts != [0; 3] => break,
            _ => {}
        }

    }

    if counts[2] > counts[0].max(counts[1]) {
        b'\t'
    } else if counts[1] > counts[0] {
        b';'
    } else {
        b','
    }
}

impl<'s> Source<'s> {
    fn parse(input: &'s str, tab: bool, clipboard: bool) -> Result<Self> {
        if input.len() > BYTES {
            return Err(SIZE.into());
        }

        if input.contains('\0') {
            return Err(INVALID.into());
        }

        let bom = !clipboard && input.starts_with(BOM);
        let text = if bom { &input[BOM.len()..] } else { input };
        let sep = if tab { b'\t' } else { separator(text) };
        let bytes = text.as_bytes();
        let mut records = Vec::new();
        let mut newline = None;
        let mut width = 0;
        let mut at = 0usize;

        loop {

            let mut fields = Vec::new();

            let end = loop {

                let start = at;

                let value = if bytes.get(at) == Some(&b'"') {

                    at += 1;

                    let mut escapes = false;

                    loop {

                        if at >= bytes.len() {
                            return Err(format_error(records.len() + 1));
                        }

                        if bytes[at] != b'"' {

                            at += 1;
                            continue;

                        }

                        if bytes.get(at + 1) == Some(&b'"') {

                            escapes = true;
                            at += 2;

                        } else {
                            break;
                        }

                    }

                    let body = &text[start + 1..at];

                    at += 1;

                    if escapes {
                        Cow::Owned(body.replace("\"\"", "\""))
                    } else {
                        Cow::Borrowed(body)
                    }

                } else {

                    while at < bytes.len() && bytes[at] != sep && !matches!(bytes[at], b'\r' | b'\n') {
                        at += 1
                    }

                    Cow::Borrowed(&text[start..at])

                };

                if value.len() > FIELD {
                    return Err(CELL_SIZE.into());
                }

                fields.push(Field {
                    value,
                    raw: &text[start..at],
                });

                if fields.len() > COLS {
                    return Err(LIMIT.into());
                }

                if at == bytes.len() {
                    break "";
                }

                if bytes[at] == sep {

                    at += 1;
                    continue;

                }

                let ending = at;

                match bytes[at] {
                    b'\r' if bytes.get(at + 1) == Some(&b'\n') => at += 2,
                    b'\r' | b'\n' => at += 1,
                    _ => return Err(format_error(records.len() + 1)),
                }

                break &text[ending..at];

            };

            if !end.is_empty() {
                newline.get_or_insert(end);
            }

            width = width.max(fields.len());
            shape(records.len() + 1, width)?;
            records.push(Record { fields, end });

            if at == bytes.len() {
                break;
            }

        }

        let trailing = records.last().is_some_and(|row| !row.end.is_empty());

        Ok(Self {
            records,
            sep,
            tab,
            bom,
            newline: newline.unwrap_or("\r\n"),
            trailing,
        })
    }

    fn values(&self) -> Value {
        Value::Array(
            self.records
                .iter()
                .map(|r| Value::Array(r.fields.iter().map(|f| Value::String(f.value.to_string())).collect()))
                .collect(),
        )
    }

    fn style(&self) -> Value {
        json!({"delimiter":(self.sep as char).to_string(),"bom":self.bom,"newline":self.newline,"trailing":self.trailing})
    }

    fn draft(style: &Value, tab: bool) -> Self {
        let sep = if tab {
            b'\t'
        } else {
            match style["delimiter"].as_str() {
                Some(";") => b';',
                Some("\t") => b'\t',
                _ => b',',
            }
        };

        let newline = match style["newline"].as_str() {
            Some("\n") => "\n",
            Some("\r") => "\r",
            _ => "\r\n",
        };

        Self {
            records: Vec::new(),
            sep,
            tab,
            bom: style["bom"] == true,
            newline,
            trailing: style["trailing"] == true,
        }
    }

    fn encode(&self, args: &Value) -> Result<String> {
        let rows = args["rows"].as_array().ok_or(INVALID)?;
        let origins = args["origins"].as_array();

        // Sorting can put a field with literal semicolons or a byte order
        // mark at the top. First retain spelling, then quote any ambiguous
        // fields if needed. Never write a file that reads back differently.
        for explicit in [false, true] {

            let body = self.encode_fields(rows, origins, explicit)?;

            if let Ok(check) = Source::parse(&body, self.tab, false)
                && check.records.len() == rows.len()
                && check.records.iter().zip(rows).all(|(record, input)| {

                    let row = input.as_array().expect("validated cells");

                    row.len() == record.fields.len() && record.fields.iter().zip(row).all(|(a, b)| b.as_str() == Some(&a.value))

                })
            {
                return Ok(body);
            }

        }

        Err("Check the delimiters in this table. The island copy is unchanged.".into())
    }

    fn encode_fields(&self, rows: &[Value], origins: Option<&Vec<Value>>, explicit: bool) -> Result<String> {
        let mut out = if self.bom { BOM.to_owned() } else { String::new() };
        let mut width = 0;

        if rows.is_empty() {
            return Err(INVALID.into());
        }

        for (r, data) in rows.iter().enumerate() {

            let row = data.as_array().ok_or(INVALID)?;

            if row.is_empty() {
                return Err(INVALID.into());
            }

            width = width.max(row.len());
            shape(rows.len(), width)?;

            let original = if let Some(ids) = origins {

                let id = ids.get(r).and_then(Value::as_i64).ok_or(INVALID)?;

                if id < 0 { None } else { self.records.get(id as usize) }

            } else {
                self.records.get(r)
            };

            let last = r + 1 == rows.len();

            for (c, cell) in row.iter().enumerate() {

                if c > 0 {
                    out.push(self.sep as char)
                }

                let text = cell.as_str().ok_or(INVALID)?;

                if text.len() > FIELD {
                    return Err(CELL_SIZE.into());
                }

                if text.contains('\0') {
                    return Err(INVALID.into());
                }

                let old = original.and_then(|rec| rec.fields.get(c));
                // A final blank record needs explicit quotes in a file
                // without a trailing line break. Otherwise it disappears.
                let blank = last && !self.trailing && r > 0 && row.len() == 1 && text.is_empty();
                let ambiguous = explicit && (text.contains([',', ';', '\t', '"']) || text.starts_with(BOM));

                if let Some(prev) = old
                    && prev.value == text
                    && !blank
                    && !ambiguous
                {
                    out.push_str(prev.raw);
                } else if blank
                    || ambiguous
                    || old.is_some_and(|f| f.raw.starts_with('"'))
                    || text.contains([self.sep as char, '\r', '\n', '"'])
                    || (r == 0 && c == 0 && text.starts_with(BOM))
                    || (r == 0 && text.contains([',', ';', '\t']))
                {

                    out.push('"');
                    out.push_str(&text.replace('"', "\"\""));
                    out.push('"');

                } else {
                    out.push_str(text);
                }

                if out.len() > BYTES {
                    return Err(SIZE.into());
                }

            }

            if !last || self.trailing {
                out.push_str(
                    self.records
                        .get(r)
                        .map(|row| row.end)
                        .filter(|end| !end.is_empty())
                        .unwrap_or(self.newline),
                );
            }

        }

        if out.len() > BYTES {
            return Err(SIZE.into());
        }

        Ok(out)
    }
}

/// Parses pasted plain text as literal cells, including multiline tab-delimited selections.
///
/// # Errors
/// Rejects oversized or malformed clipboard data and input containing NULs.
fn paste(text: &str) -> Result<Value> {
    if text.len() > BYTES {
        return Err(SIZE.into());
    }

    if text.contains('\0') {
        return Err(INVALID.into());
    }

    // An ordinary single value may itself be quoted prose. Treat quotes as
    // field syntax only in a rectangular tab/newline clipboard payload.
    if !text.contains(['\t', '\r', '\n']) {

        if text.len() > FIELD {
            return Err(CELL_SIZE.into());
        }

        return Ok(json!({"rows":[[text]]}));

    }

    Ok(json!({"rows":Source::parse(text,true,true)?.values()}))
}

/// A command targeting the clipboard or an existing island table.
enum TableAction {
    /// Decode clipboard text without opening an asset.
    Paste,
    /// Save the request's rows as a separate island copy.
    Duplicate,
    /// Read or edit the contents of the selected table.
    Edit(EditAction),
}

/// Operations resolved after opening the table contents.
#[derive(Clone, Copy)]
enum EditAction {
    /// Return the current rows and style.
    Read,
    /// Replace the current rows if the caller's version is up to date.
    Save,
    /// Report the unsupported action after ordinary asset and format checks.
    Unknown,
}

impl TableAction {
    /// Decodes a wire action. Missing or non-string actions select the default read.
    fn parse(action: Option<&str>) -> Self {
        match action {
            Some("paste") => Self::Paste,
            Some("duplicate") => Self::Duplicate,
            Some("read") | None => Self::Edit(EditAction::Read),
            Some("save") => Self::Edit(EditAction::Save),
            Some(_) => Self::Edit(EditAction::Unknown),
        }
    }
}

/// Naming and delimiter conventions of an editable island table.
#[derive(Clone, Copy, PartialEq, Eq)]
enum TableFormat {
    /// A comma-separated file, with alternate separators allowed for existing data.
    Csv,
    /// A file that always uses tabs between cells.
    Tsv,
}

impl TableFormat {
    /// Returns the canonical filename suffix for a copy.
    fn extension(self) -> &'static str {
        match self {
            Self::Csv => "csv",
            Self::Tsv => "tsv",
        }
    }
}

/// A table asset with a supported suffix and a path within its managed content directory.
struct TableAsset<'request> {
    /// The managed asset identifier from the request.
    asset: &'request str,
    /// Resolved path used for the table's original filename.
    path: PathBuf,
    /// Format selected by the original filename suffix.
    format: TableFormat,
}

impl<'request> TableAsset<'request> {
    /// Resolves an island table and checks that its content path is inside the managed asset directory.
    ///
    /// # Errors
    /// Rejects missing or invalid assets, unsupported suffixes, and content paths outside the asset directory.
    fn open(root: &Path, arguments: &'request Value) -> Result<Self> {
        let asset = arguments["asset"].as_str().ok_or(MANAGED)?;
        let path = files::file_path(root, asset)?.canonicalize().map_err(|_| MANAGED)?;
        let base = root.canonicalize().map_err(|_| MANAGED)?;

        if path.parent() != Some(base.join("Objects").join(asset).join("content").as_path()) {
            return Err(MANAGED.into());
        }

        let format = match path.extension().and_then(|extension| extension.to_str()) {
            Some(extension) if extension.eq_ignore_ascii_case("csv") => TableFormat::Csv,
            Some(extension) if extension.eq_ignore_ascii_case("tsv") => TableFormat::Tsv,
            _ => return Err(MANAGED.into()),
        };

        Ok(Self { asset, path, format })
    }

    /// Saves the supplied rows as a new copy using the request's style and the original table format.
    ///
    /// # Errors
    /// Rejects invalid rows and propagates cancellation or storage failures.
    fn duplicate(&self, context: &Context, root: &Path, arguments: &Value) -> Result<Value> {
        let body = Source::draft(&arguments["style"], self.format == TableFormat::Tsv).encode(arguments)?;
        let title = self.path.file_stem().and_then(|stem| stem.to_str()).unwrap_or("Table");
        let title = if title.len() <= 200 { title } else { "Table" };
        let name = format!("{title} (copy).{}", self.format.extension());

        files::bring(context, root, &name, body.as_bytes(), body.len() as u64)
    }

    /// Reads or saves the selected table. A concurrent change returns the existing conflict response.
    ///
    /// # Errors
    /// Reports invalid table contents, unsupported actions, and any non-conflict file failures.
    fn edit(&self, root: &Path, arguments: &Value, action: EditAction) -> Result<Value> {
        let previous = files::read_managed_document(root, self.asset)?;

        if matches!(action, EditAction::Save) && arguments["hash"].as_str() != Some(previous.hash.as_str()) {
            return Ok(json!({"conflict":true}));
        }

        let source = Source::parse(&previous.text, self.format == TableFormat::Tsv, false)?;

        match action {
            EditAction::Read => Ok(json!({"rows":source.values(),"style":source.style(),
                "hash":previous.hash,"name":previous.name,"bytes":previous.bytes})),

            EditAction::Save => {

                let text = source.encode(arguments)?;

                match files::replace_managed_document(root, self.asset, &previous.hash, &text) {
                    Err(problem) if problem.contains("changed on disk") => Ok(json!({"conflict":true})),
                    result => result,
                }

            }

            EditAction::Unknown => Err("Unknown table action.".into()),
        }
    }
}

/// Runs a clipboard or managed table operation requested by the game.
///
/// # Errors
/// Rejects malformed clipboard input, missing or invalid tables, unsupported actions, and storage failures.
pub fn execute(context: &Context, root: &Path, arguments: &Value) -> Result<Value> {
    match TableAction::parse(arguments["action"].as_str()) {
        TableAction::Paste => paste(arguments["text"].as_str().ok_or(INVALID)?),
        TableAction::Duplicate => TableAsset::open(root, arguments)?.duplicate(context, root, arguments),
        TableAction::Edit(action) => TableAsset::open(root, arguments)?.edit(root, arguments, action),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn import(root: &Path, name: &str, text: &str) -> Value {
        files::bring(&Context::isolated(), root, name, text.as_bytes(), text.len() as u64).unwrap()
    }

    #[test]
    fn preserve_spelling_bom_escapes_and_mixed_newlines() {
        let original = "\u{feff}\"Name\",Qty,Notes\r\nLily,\"007\",\"one,\r\ntwo \"\"stars\"\"\"\nMoss,03,\r";
        let source = Source::parse(original, false, false).unwrap();
        let mut args = json!({"rows":source.values()});

        assert_eq!(args["rows"][1][2], "one,\r\ntwo \"stars\"");
        assert_eq!(source.encode(&args).unwrap(), original);

        args["rows"][1][1] = json!("19");

        assert_eq!(source.encode(&args).unwrap(), original.replace("007", "19"));

        args["rows"][2][2] = json!("literal, \"quote\"");

        let saved = source.encode(&args).unwrap();

        assert_eq!(Source::parse(&saved, false, false).unwrap().values(), args["rows"]);
    }

    #[test]
    fn sorted_rows_keep_original_field_formatting() {
        let table = Source::parse("Name;Cost\r\nSnow;\"0,10\"\nCloud;2,55", false, false).unwrap();
        let rows = table.values();
        let args = json!({"rows":[rows[0],rows[2],rows[1]],"origins":[0,2,1]});

        assert_eq!(table.encode(&args).unwrap(), "Name;Cost\r\nCloud;2,55\nSnow;\"0,10\"");
    }

    #[test]
    fn ragged_empty_and_trailing_rows_roundtrip() {
        for text in [
            "",
            "\n",
            "\n\n",
            ",\n,\n",
            "a,b,c\r\nxy\r\nx,",
            "a\r\n\"\"",
            "\"\n\"",
            "a\tb\nc\td\n",
        ] {

            let src = Source::parse(text, false, false).unwrap();

            assert_eq!(src.encode(&json!({"rows":src.values()})).unwrap(), text);

        }

        let src = Source::parse("A", false, false).unwrap();

        assert_eq!(src.encode(&json!({"rows":[["A"],[""]]})).unwrap(), "A\r\n\"\"");

        let tab = Source::parse("x,y\tz\n一\t二", true, false).unwrap();

        assert_eq!(tab.values(), json!([["x,y", "z"], ["一", "二"]]));
    }

    #[test]
    fn sorted_titles_and_ambiguous_separators_still_roundtrip() {
        for input in [
            "Item,Notes\nFlower,a;b;c;d",
            "Item;Notes\nFlower,a,b,c,d",
            "Item,Notes\n\u{feff}Flower,red",
        ] {

            let src = Source::parse(input, false, false).unwrap();
            let rows = src.values();
            let args = json!({"rows":[rows[1],rows[0]],"origins":[1,0]});
            let saved = src.encode(&args).unwrap();

            assert_eq!(Source::parse(&saved, false, false).unwrap().values(), args["rows"]);

        }

        let titled = Source::parse("Species\nName;Count\nIris;6", false, false).unwrap();

        assert_eq!(titled.values()[2][1], "6");
    }

    #[test]
    fn clipboard_is_literal_tabular_text() {
        assert_eq!(paste("=SUM(1,2)").unwrap()["rows"][0][0], "=SUM(1,2)");
        assert_eq!(paste("\"a\"").unwrap()["rows"][0][0], "\"a\"");
        assert_eq!(
            paste("a\t\"one\ntwo\"\r\n001\t=2+2\r\n").unwrap()["rows"],
            json!([["a", "one\ntwo"], ["001", "=2+2"]])
        );

        assert!(paste("\"unfinished\n").is_err());
    }

    #[test]
    fn an_unknown_table_action_still_checks_asset_and_content_first() {
        let directory = tempfile::tempdir().unwrap();
        let root = directory.path();
        let context = Context::isolated();
        let ready = import(root, "Ready.tsv", "name\tcount");
        let malformed = import(root, "Broken.csv", "name,\"broken\"tail");

        assert_eq!(execute(&context, root, &json!({"action":"invalid"})).unwrap_err(), MANAGED);
        assert_eq!(
            execute(&context, root, &json!({"action":"invalid","asset":malformed["asset"]})).unwrap_err(),
            format_error(1)
        );
        assert_eq!(
            execute(&context, root, &json!({"action":"invalid","asset":ready["asset"]})).unwrap_err(),
            "Unknown table action."
        );
    }

    #[test]
    fn a_non_string_table_action_defaults_to_reading_the_managed_asset() {
        let directory = tempfile::tempdir().unwrap();
        let root = directory.path();
        let asset = import(root, "Counts.TSV", "pear\t002");
        let result = execute(&Context::isolated(), root, &json!({"action":7,"asset":asset["asset"]})).unwrap();

        assert_eq!(result["rows"], json!([["pear", "002"]]));
    }

    #[test]
    fn bounded_invalid_inputs_are_rejected() {
        assert!(Source::parse("a,\"bad\"tail", false, false).is_err());
        assert!(Source::parse("a,\0", false, false).is_err());
        assert!(Source::parse(&"x".repeat(FIELD + 1), false, false).is_err());
        assert!(Source::parse(&",".repeat(COLS), false, false).is_err());
        assert!(Source::parse(&"x\n".repeat(ROWS + 1), false, false).is_err());
        assert!(shape(1000, 251).is_err());
    }

    #[test]
    fn imported_save_and_conflict_never_touch_the_source() {
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path();
        let ctx = Context::isolated();
        let file = root.join("Counts.csv");

        std::fs::write(&file, "title,count\npear,001").unwrap();

        let prop = files::execute(&ctx, root, "import", &json!({"path":file})).unwrap();
        let id = &prop["asset"];
        let table = execute(&ctx, root, &json!({"asset":id})).unwrap();
        let mut save = json!({"action":"save","asset":id,"hash":table["hash"],"rows":table["rows"]});

        save["rows"][1][1] = json!("=2+2");

        let changed = execute(&ctx, root, &save).unwrap();

        assert_ne!(changed["hash"], table["hash"]);

        assert_eq!(std::fs::read_to_string(&file).unwrap(), "title,count\npear,001");

        let path = files::file_path(root, id.as_str().unwrap()).unwrap();

        assert_eq!(std::fs::read_to_string(&path).unwrap(), "title,count\npear,=2+2");

        std::fs::write(&path, "outside edit").unwrap();

        assert_eq!(execute(&ctx, root, &save).unwrap()["conflict"], true);
        assert_eq!(std::fs::read_to_string(&path).unwrap(), "outside edit");

        save["action"] = json!("duplicate");
        save["style"] = table["style"].clone();

        let copy = execute(&ctx, root, &save).unwrap();

        assert_ne!(copy["asset"], prop["asset"]);

        assert_eq!(execute(&ctx, root, &copy).unwrap()["rows"], save["rows"]);
        assert_eq!(std::fs::read_to_string(&path).unwrap(), "outside edit");

        let note = import(root, "Note.txt", "x,y");

        assert!(execute(&ctx, root, &note).is_err());
        assert!(execute(&ctx, root, &json!({"project":root,"relative":"Counts.csv"})).is_err());
        assert!(execute(&ctx, root, &json!({"asset":"../Counts.csv"})).is_err());
    }
}
