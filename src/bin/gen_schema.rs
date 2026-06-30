//! Dev tool (the `gen` feature): prints the inbound `SharePayload` JSON Schema to
//! stdout. `pnpm generate-types` pipes it through `json-schema-to-zod` into
//! `guest-js/schemas.ts`. Never built for normal library or consumer builds.
//!
//! Subschemas are INLINED (no `$ref`/`definitions`) because `json-schema-to-zod`
//! renders unresolved local refs as `z.any()`, which would erase `SharedItem`.

use schemars::gen::SchemaSettings;
use tauri_plugin_sharehub::SharePayload;

fn main() {
    let settings = SchemaSettings::draft07().with(|s| s.inline_subschemas = true);
    let schema = settings
        .into_generator()
        .into_root_schema_for::<SharePayload>();
    println!(
        "{}",
        serde_json::to_string_pretty(&schema).expect("serialize schema")
    );
}
