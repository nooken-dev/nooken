use godot::prelude::*;
use toml::{Table, Value};

#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct GameConfigParser;

#[godot_api]
impl GameConfigParser {
    #[func]
    fn parse(&self, source: GString) -> VarDictionary {
        let source = source.to_string();
        let mut result = VarDictionary::new();
        match toml::from_str::<Table>(source.trim_start_matches('\u{feff}')) {
            Ok(values) => result.set("values", &dictionary(values).to_variant()),
            Err(error) => result.set("error", &GString::from(&error.to_string()).to_variant()),
        }
        result
    }
}

fn dictionary(table: Table) -> VarDictionary {
    let mut entries = VarDictionary::new();
    for (key, value) in table {
        entries.set(&GString::from(&key).to_variant(), &variant(value));
    }
    entries
}

fn variant(value: Value) -> Variant {
    match value {
        Value::String(value) => GString::from(&value).to_variant(),
        Value::Integer(value) => value.to_variant(),
        Value::Float(value) => value.to_variant(),
        Value::Boolean(value) => value.to_variant(),
        Value::Datetime(value) => GString::from(&value.to_string()).to_variant(),
        Value::Array(values) => values
            .into_iter()
            .map(variant)
            .collect::<VarArray>()
            .to_variant(),
        Value::Table(value) => dictionary(value).to_variant(),
    }
}
