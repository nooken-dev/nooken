//! Closed schema rules shared by tool discovery and argument validation.

use serde_json::{Map, Value, json};
use std::collections::HashSet;
use unicode_general_category::{GeneralCategory, get_general_category};

/// A required or optional property of an object schema.
#[derive(Clone)]
pub(super) struct Field {
    /// Property name understood by Godot or the server's local tool handler.
    name: &'static str,
    /// Rule for a supplied value.
    schema: Schema,
    /// Whether a caller must include the property.
    required: bool,
}

impl Field {
    /// Declares a property that callers may omit.
    pub(super) const fn optional(name: &'static str, schema: Schema) -> Self {
        Self {
            name,
            schema,
            required: false,
        }
    }

    /// Declares a property that callers must supply.
    pub(super) const fn required(name: &'static str, schema: Schema) -> Self {
        Self {
            name,
            schema,
            required: true,
        }
    }
}

/// An object that accepts only its declared fields.
#[derive(Clone)]
pub(super) struct Object {
    /// Named properties in required-field publication order.
    fields: Vec<Field>,
}

impl Object {
    /// Wraps named object fields and their requirements in one schema.
    pub(super) const fn new(fields: Vec<Field>) -> Self {
        Self { fields }
    }

    /// Accepts only known properties with valid values and all required properties present.
    pub(super) fn accepts(&self, arguments: &Map<String, Value>, meetings_enabled: bool) -> bool {
        self.fields
            .iter()
            .filter(|field| field.required)
            .all(|field| arguments.contains_key(field.name))
            && arguments.iter().all(|(name, value)| {
                self.fields
                    .iter()
                    .find(|field| field.name == name)
                    .is_some_and(|field| field.schema.accepts(value, meetings_enabled))
            })
    }

    /// Publishes the closed MCP object schema for this argument set.
    pub(super) fn discovery_schema(&self, meetings_enabled: bool) -> Value {
        let mut definition = Map::new();
        self.write_definition(&mut definition, meetings_enabled);
        Value::Object(definition)
    }

    /// Writes the object shape and its required property names.
    fn write_definition(&self, definition: &mut Map<String, Value>, meetings_enabled: bool) {
        let properties = self
            .fields
            .iter()
            .map(|field| (field.name.to_owned(), field.schema.discovery_schema(meetings_enabled)))
            .collect();
        let required = self
            .fields
            .iter()
            .filter(|field| field.required)
            .map(|field| json!(field.name))
            .collect();
        definition.extend([
            ("type".to_owned(), json!("object")),
            ("properties".to_owned(), Value::Object(properties)),
            ("required".to_owned(), Value::Array(required)),
            ("additionalProperties".to_owned(), json!(false)),
        ]);
    }
}

/// A finite numeric limit, keeping integer spellings when published in JSON.
#[derive(Clone, Copy)]
pub(super) enum NumberBound {
    /// An integral limit representable exactly as a double.
    Whole(i32),
    /// A decimal limit from the game tool definition.
    Decimal(f64),
}

impl From<i32> for NumberBound {
    /// Preserves an integer-valued number limit in the wire schema.
    fn from(bound: i32) -> Self {
        Self::Whole(bound)
    }
}

impl From<f64> for NumberBound {
    /// Preserves a decimal-valued number limit in the wire schema.
    fn from(bound: f64) -> Self {
        Self::Decimal(bound)
    }
}

impl NumberBound {
    /// Returns the double used to compare a JSON number with this limit.
    fn number(self) -> f64 {
        match self {
            Self::Whole(bound) => f64::from(bound),
            Self::Decimal(bound) => bound,
        }
    }

    /// Publishes the configured limit as a JSON number.
    fn definition(self) -> Value {
        match self {
            Self::Whole(bound) => json!(bound),
            Self::Decimal(bound) => json!(bound),
        }
    }
}

/// String whitespace policy. All strings reject other nonprintable characters.
#[derive(Clone, Copy)]
enum StringFormat {
    /// A single line of printable characters.
    Printable,
    /// Text/plain content additionally permits CR, LF and tab.
    PlainText,
}

/// Length and whitespace constraints for free-form strings.
#[derive(Clone, Copy)]
struct Text {
    /// The minimum character count if specified by the published schema.
    minimum: Option<usize>,
    /// Maximum Unicode scalar count, independent of UTF-8 byte length.
    maximum: usize,
    /// Whether to accept line breaks and tabs in this field.
    format: StringFormat,
}

impl Text {
    /// Constructs a single-line string rule with an optional minimum and a fixed maximum.
    const fn printable(minimum: Option<usize>, maximum: usize) -> Self {
        Self {
            minimum,
            maximum,
            format: StringFormat::Printable,
        }
    }

    /// Checks the Unicode character count and the field's permitted whitespace.
    fn accepts(self, value: &str) -> bool {
        let length = value.chars().count();
        length <= self.maximum
            && self.minimum.is_none_or(|minimum| length >= minimum)
            && value.chars().all(|character| {
                is_printable(character) || (matches!(self.format, StringFormat::PlainText) && matches!(character, '\t' | '\n' | '\r'))
            })
    }

    /// Writes the JSON Schema keywords for this string rule.
    fn write_definition(self, definition: &mut Map<String, Value>) {
        definition.insert("type".to_owned(), json!("string"));
        if let Some(minimum) = self.minimum {
            definition.insert("minLength".to_owned(), json!(minimum));
        }
        definition.insert("maxLength".to_owned(), json!(self.maximum));
        if matches!(self.format, StringFormat::PlainText) {
            definition.insert("contentMediaType".to_owned(), json!("text/plain"));
        }
    }
}

/// Matches the previous server's printable-character rule using Unicode general categories.
fn is_printable(character: char) -> bool {
    if character.is_ascii() {
        return matches!(character, ' '..='~');
    }
    !matches!(
        get_general_category(character),
        GeneralCategory::Control
            | GeneralCategory::Format
            | GeneralCategory::Unassigned
            | GeneralCategory::PrivateUse
            | GeneralCategory::Surrogate
            | GeneralCategory::SpaceSeparator
            | GeneralCategory::LineSeparator
            | GeneralCategory::ParagraphSeparator
    )
}

/// A closed set of strings, optionally extended by a single Meetings contribution.
#[derive(Clone, Copy)]
struct Choice {
    /// Values available to every client.
    values: &'static [&'static str],
    /// The additional value allowed once Meetings is enabled.
    meetings_value: Option<&'static str>,
}

impl Choice {
    /// Iterates choices in their published order for the active plugin state.
    fn values(self, meetings_enabled: bool) -> impl Iterator<Item = &'static str> {
        self.values.iter().copied().chain(self.meetings_value.filter(|_| meetings_enabled))
    }
}

/// Number bounds for an integer, including integer-valued JSON floats.
#[derive(Clone, Copy)]
struct IntegerRange {
    /// Required inclusive lower bound.
    minimum: i64,
    /// Inclusive upper bound, when specified.
    maximum: Option<i64>,
}

impl IntegerRange {
    /// Checks a JSON number for integer type and inclusive bounds without accepting booleans.
    fn accepts(self, value: &Value) -> bool {
        let Some(number) = value.as_number() else {
            return false;
        };
        if let Some(integer) = number.as_i64() {
            return integer >= self.minimum && self.maximum.is_none_or(|maximum| integer <= maximum);
        }
        if number.is_u64() {
            return self.maximum.is_none();
        }
        number.as_f64().is_some_and(|decimal| {
            decimal.fract() == 0.0
                && serde_json::Number::from(self.minimum)
                    .as_f64()
                    .is_some_and(|minimum| decimal >= minimum)
                && self
                    .maximum
                    .is_none_or(|maximum| serde_json::Number::from(maximum).as_f64().is_some_and(|maximum| decimal <= maximum))
        })
    }
}

/// The item rule for an array, distinguishing repeated JSON values from a string set.
#[derive(Clone)]
enum ArrayItems {
    /// An ordered sequence of values, each checked against its schema.
    Repeated(Box<Schema>),
    /// A sequence of distinct strings, each checked against the same bounded text rule.
    UniqueText(Text),
}

/// Bounded or open-ended arrays of one item type.
#[derive(Clone)]
struct Array {
    /// Inclusive minimum item count.
    minimum: usize,
    /// Inclusive maximum item count if configured.
    maximum: Option<usize>,
    /// Shapes and uniqueness rule for individual items.
    items: ArrayItems,
}

impl Array {
    /// Checks the array length before inspecting item types or uniqueness.
    fn accepts(&self, values: &[Value], meetings_enabled: bool) -> bool {
        if values.len() < self.minimum || self.maximum.is_some_and(|maximum| values.len() > maximum) {
            return false;
        }

        match &self.items {
            ArrayItems::Repeated(schema) => values.iter().all(|value| schema.accepts(value, meetings_enabled)),
            ArrayItems::UniqueText(rule) => {
                let mut seen = HashSet::new();
                values
                    .iter()
                    .all(|value| value.as_str().is_some_and(|text| rule.accepts(text) && seen.insert(text)))
            }
        }
    }

    /// Writes the collection constraints and the nested item definition for discovery.
    fn write_definition(&self, definition: &mut Map<String, Value>, meetings_enabled: bool) {
        definition.insert("type".to_owned(), json!("array"));
        definition.insert("minItems".to_owned(), json!(self.minimum));
        if let Some(maximum) = self.maximum {
            definition.insert("maxItems".to_owned(), json!(maximum));
        }
        let item = match &self.items {
            ArrayItems::Repeated(schema) => schema.discovery_schema(meetings_enabled),
            ArrayItems::UniqueText(text) => {
                definition.insert("uniqueItems".to_owned(), json!(true));
                let mut item = Map::new();
                text.write_definition(&mut item);
                Value::Object(item)
            }
        };
        definition.insert("items".to_owned(), item);
    }
}

/// A supported JSON argument form. Each variant carries its required constraints.
#[derive(Clone)]
enum Rule {
    /// A JSON boolean.
    Flag,
    /// Bounded free-form text.
    Text(Text),
    /// A closed set of named choices.
    Choice(Choice),
    /// A bounded numeric value that permits fractions.
    Number {
        /// Inclusive lower bound.
        minimum: NumberBound,
        /// Inclusive upper bound.
        maximum: NumberBound,
    },
    /// An integer with a required minimum and optional maximum.
    Integer(IntegerRange),
    /// A sequence with an item rule and item limits.
    Array(Array),
    /// A closed object of typed properties.
    Object(Object),
}

/// A rule used for both argument validation and MCP documentation.
#[derive(Clone)]
pub(super) struct Schema {
    /// Data constraints for this argument or nested argument value.
    rule: Rule,
    /// Optional agent-facing description for discovery.
    description: Option<&'static str>,
}

impl Schema {
    /// Wraps a typed rule with no optional discovery description.
    const fn new(rule: Rule) -> Self {
        Self { rule, description: None }
    }

    /// Declares a strict JSON boolean.
    pub(super) const fn flag() -> Self {
        Self::new(Rule::Flag)
    }

    /// Declares bounded printable text without line breaks or tabs.
    pub(super) const fn text(minimum: Option<usize>, maximum: usize) -> Self {
        Self::new(Rule::Text(Text::printable(minimum, maximum)))
    }

    /// Declares a printable handle of exactly the given number of characters.
    pub(super) const fn handle(length: usize) -> Self {
        Self::text(Some(length), length)
    }

    /// Declares bounded text/plain content, allowing newlines and tabs.
    pub(super) const fn plain_text(maximum: usize) -> Self {
        Self::new(Rule::Text(Text {
            minimum: None,
            maximum,
            format: StringFormat::PlainText,
        }))
    }

    /// Declares a closed set of literal strings.
    pub(super) const fn choice(values: &'static [&'static str]) -> Self {
        Self::new(Rule::Choice(Choice {
            values,
            meetings_value: None,
        }))
    }

    /// Declares a panel choice extended by the Meetings panel while the plugin is active.
    pub(super) const fn panels(values: &'static [&'static str]) -> Self {
        Self::new(Rule::Choice(Choice {
            values,
            meetings_value: Some("meetings"),
        }))
    }

    /// Declares an inclusive range of numbers, allowing fractions.
    pub(super) fn number(minimum: impl Into<NumberBound>, maximum: impl Into<NumberBound>) -> Self {
        Self::new(Rule::Number {
            minimum: minimum.into(),
            maximum: maximum.into(),
        })
    }

    /// Declares an inclusive range of whole numbers.
    pub(super) const fn integer(minimum: i64, maximum: i64) -> Self {
        Self::new(Rule::Integer(IntegerRange {
            minimum,
            maximum: Some(maximum),
        }))
    }

    /// Declares a whole number with a lower bound and no explicit upper bound.
    pub(super) const fn integer_at_least(minimum: i64) -> Self {
        Self::new(Rule::Integer(IntegerRange { minimum, maximum: None }))
    }

    /// Declares a closed object containing the given fields.
    pub(super) const fn object(fields: Vec<Field>) -> Self {
        Self::new(Rule::Object(Object::new(fields)))
    }

    /// Declares a bounded array of values with a single shared item schema.
    pub(super) fn array(minimum: usize, maximum: usize, item: Self) -> Self {
        Self::new(Rule::Array(Array {
            minimum,
            maximum: Some(maximum),
            items: ArrayItems::Repeated(Box::new(item)),
        }))
    }

    /// Declares an array of distinct, nonempty strings without an explicit item count maximum.
    pub(super) const fn distinct_strings(minimum: usize, maximum_string_length: usize) -> Self {
        Self::new(Rule::Array(Array {
            minimum,
            maximum: None,
            items: ArrayItems::UniqueText(Text::printable(Some(1), maximum_string_length)),
        }))
    }

    /// Adds agent-facing documentation without changing the acceptance rule.
    pub(super) const fn described(mut self, description: &'static str) -> Self {
        self.description = Some(description);
        self
    }

    /// Checks a supplied JSON value against the same rule presented to clients.
    fn accepts(&self, value: &Value, meetings_enabled: bool) -> bool {
        match &self.rule {
            Rule::Flag => value.is_boolean(),
            Rule::Text(rule) => value.as_str().is_some_and(|value| rule.accepts(value)),
            Rule::Choice(rule) => value
                .as_str()
                .is_some_and(|value| rule.values(meetings_enabled).any(|option| value == option)),
            Rule::Number { minimum, maximum } => value
                .as_f64()
                .is_some_and(|value| (minimum.number()..=maximum.number()).contains(&value)),
            Rule::Integer(rule) => rule.accepts(value),
            Rule::Array(rule) => value.as_array().is_some_and(|values| rule.accepts(values, meetings_enabled)),
            Rule::Object(rule) => value.as_object().is_some_and(|arguments| rule.accepts(arguments, meetings_enabled)),
        }
    }

    /// Builds the MCP schema for this field, including any description and plugin-specific choices.
    fn discovery_schema(&self, meetings_enabled: bool) -> Value {
        let mut definition = Map::new();
        match &self.rule {
            Rule::Flag => {
                definition.insert("type".to_owned(), json!("boolean"));
            }
            Rule::Text(rule) => rule.write_definition(&mut definition),
            Rule::Choice(rule) => {
                definition.insert("type".to_owned(), json!("string"));
                definition.insert(
                    "enum".to_owned(),
                    Value::Array(rule.values(meetings_enabled).map(Value::from).collect()),
                );
            }
            Rule::Number { minimum, maximum } => {
                definition.insert("type".to_owned(), json!("number"));
                definition.insert("minimum".to_owned(), minimum.definition());
                definition.insert("maximum".to_owned(), maximum.definition());
            }
            Rule::Integer(rule) => {
                definition.insert("type".to_owned(), json!("integer"));
                definition.insert("minimum".to_owned(), json!(rule.minimum));
                if let Some(maximum) = rule.maximum {
                    definition.insert("maximum".to_owned(), json!(maximum));
                }
            }
            Rule::Array(rule) => rule.write_definition(&mut definition, meetings_enabled),
            Rule::Object(rule) => rule.write_definition(&mut definition, meetings_enabled),
        }
        if let Some(description) = self.description {
            definition.insert("description".to_owned(), json!(description));
        }
        Value::Object(definition)
    }
}

#[cfg(test)]
mod tests {
    //! Boundary cases shared by the published schemas.

    use super::{Field, Schema};
    use serde_json::json;

    /// JSON booleans and fractions cannot be substituted for whole numbers.
    #[test]
    fn integer_accepts_integral_floats_and_rejects_other_types() {
        let schema = Schema::integer(-4, 10);
        assert!(schema.accepts(&json!(1.0), false));
        for value in [json!(true), json!(1.5), json!(11), json!(-5)] {
            assert!(!schema.accepts(&value, false));
        }
    }

    /// Unicode scalars count as one character and only text/plain accepts explicit formatting whitespace.
    #[test]
    fn strings_apply_printability_and_whitespace_policies() {
        let single_line = Schema::handle(1);
        assert!(single_line.accepts(&json!("鳥"), false));
        for value in ["\t", "\n", "\r", "\u{00a0}", "\u{200d}", "\u{e000}"] {
            assert!(!single_line.accepts(&json!(value), false));
        }
        assert!(Schema::plain_text(4).accepts(&json!("鳥\n\t\r"), false));
    }

    /// A nested object requires its declared fields and refuses extras.
    #[test]
    fn nested_object_checks_required_and_unknown_fields() {
        let schema = Schema::object(vec![Field::required("ready", Schema::flag())]);
        assert!(schema.accepts(&json!({"ready": true}), false));
        for invalid in [json!({}), json!({"ready": true, "other": true}), json!({"ready": "yes"})] {
            assert!(!schema.accepts(&invalid, false));
        }
    }

    /// App sets require at least one distinct string ID.
    #[test]
    fn distinct_strings_reject_duplicate_and_non_string_values() {
        let schema = Schema::distinct_strings(1, 5);
        assert!(schema.accepts(&json!(["one", "two"]), false));
        for invalid in [json!([]), json!(["one", "one"]), json!(["one", 2])] {
            assert!(!schema.accepts(&invalid, false));
        }
    }
}
