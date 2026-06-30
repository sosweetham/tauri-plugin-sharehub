//! Wire types for the plugin — the single Rust source of truth for every shape that
//! crosses a language boundary.
//!
//! TypeScript types + runtime validation are generated from these via `schemars`
//! JSON Schema -> Zod (`guest-js/schemas.ts`), enabled by the dev-only `gen` feature.
//! Run `pnpm generate-types` after editing. The iOS / Android plugins mirror these
//! shapes in their hand-written decode structs.

use serde::{Deserialize, Serialize};

#[cfg_attr(feature = "gen", derive(schemars::JsonSchema))]
#[derive(Debug, Clone, Copy, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum RectEdge {
    Top,
    Bottom,
    Left,
    Right,
}

#[cfg_attr(feature = "gen", derive(schemars::JsonSchema))]
#[derive(Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SharePosition {
    pub x: f64,
    pub y: f64,
    /// macOS only: which edge the picker appears from
    #[serde(skip_serializing_if = "Option::is_none")]
    pub preferred_edge: Option<RectEdge>,
}

#[cfg_attr(feature = "gen", derive(schemars::JsonSchema))]
#[derive(Debug, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ShareTextOptions {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub mime_type: Option<String>,
    /// Position for the share sheet (iPad/macOS only)
    #[serde(skip_serializing_if = "Option::is_none")]
    pub position: Option<SharePosition>,
}

#[derive(Serialize)]
pub struct ShareTextPayload {
    pub text: String,
    #[serde(flatten)]
    pub options: ShareTextOptions,
}

#[cfg_attr(feature = "gen", derive(schemars::JsonSchema))]
#[derive(Debug, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ShareFileOptions {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub mime_type: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub title: Option<String>,
    /// Position for the share sheet (iPad/macOS only)
    #[serde(skip_serializing_if = "Option::is_none")]
    pub position: Option<SharePosition>,
}

#[derive(Serialize)]
pub struct ShareFilePayload {
    pub url: String,
    #[serde(flatten)]
    pub options: ShareFileOptions,
}

// ----- Share IN (receive / share-target) -----

/// The kind of a received share item. Flat string (not a serde-tagged enum) so the
/// `schemars` JSON Schema converts to a clean `z.enum([...])` on the Zod side.
#[cfg_attr(feature = "gen", derive(schemars::JsonSchema))]
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum SharedItemKind {
    // No per-variant docs: schemars then emits a plain `enum: [...]` (a clean
    // `z.enum(...)`) instead of a `oneOf` of described consts (a verbose union).
    Text,
    Url,
    Image,
    File,
}

/// One item handed to the app by an external app's share action.
///
/// **Metadata only** -- bytes are fetched lazily via `read_shared_item(id)`. This is the
/// public wire shape crossing the JS bridge (the on-disk path stays behind the Rust
/// boundary).
#[cfg_attr(feature = "gen", derive(schemars::JsonSchema))]
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SharedItem {
    /// Stable id for this item within the current pending batch.
    pub id: String,
    /// Discriminates how to interpret the remaining fields.
    pub kind: SharedItemKind,
    /// Present for `text` / `url` items.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub text: Option<String>,
    /// Present for `url` items (the shared link).
    #[serde(skip_serializing_if = "Option::is_none")]
    pub url: Option<String>,
    /// Original display name for `image` / `file` items.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub name: Option<String>,
    /// Best-effort MIME type for `image` / `file` items.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub mime_type: Option<String>,
    /// Size in bytes for `image` / `file` items, when known.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub size: Option<u64>,
}

/// The set of items currently waiting to be consumed by the app.
#[cfg_attr(feature = "gen", derive(schemars::JsonSchema))]
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SharePayload {
    pub items: Vec<SharedItem>,
}

/// Native-side representation of a pending item, including the on-disk `path` the
/// native layer copied the blob to. Deserialized from the mobile plugin and never
/// exposed to JS; the Rust bridge keeps an id -> path map and reads bytes itself.
#[cfg(mobile)]
#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct RawSharedItem {
    pub id: String,
    pub kind: SharedItemKind,
    pub text: Option<String>,
    pub url: Option<String>,
    pub name: Option<String>,
    pub mime_type: Option<String>,
    pub size: Option<u64>,
    /// Absolute path inside the app's App Group container (iOS) / filesDir (Android).
    pub path: Option<String>,
}

#[cfg(mobile)]
#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct RawSharePayload {
    pub items: Vec<RawSharedItem>,
}

#[cfg(test)]
mod tests {
    // Tests legitimately unwrap on known-good fixtures.
    #![allow(clippy::unwrap_used)]
    use super::*;

    #[test]
    fn shared_item_serializes_camel_case_and_skips_none() {
        let item = SharedItem {
            id: "abc".into(),
            kind: SharedItemKind::Image,
            text: None,
            url: None,
            name: Some("IMG_1.jpg".into()),
            mime_type: Some("image/jpeg".into()),
            size: Some(2048),
        };
        let json = serde_json::to_string(&item).unwrap();
        assert!(json.contains("\"kind\":\"image\""));
        assert!(json.contains("\"mimeType\":\"image/jpeg\""));
        // skip_serializing_if drops the None fields entirely.
        assert!(!json.contains("\"text\""));
        assert!(!json.contains("\"url\""));
    }

    #[test]
    fn share_payload_round_trips() {
        let payload = SharePayload {
            items: vec![
                SharedItem {
                    id: "1".into(),
                    kind: SharedItemKind::Text,
                    text: Some("hello".into()),
                    url: None,
                    name: None,
                    mime_type: None,
                    size: None,
                },
                SharedItem {
                    id: "2".into(),
                    kind: SharedItemKind::Url,
                    text: Some("https://pendi.io".into()),
                    url: Some("https://pendi.io".into()),
                    name: None,
                    mime_type: None,
                    size: None,
                },
            ],
        };
        let json = serde_json::to_string(&payload).unwrap();
        let back: SharePayload = serde_json::from_str(&json).unwrap();
        assert_eq!(back.items.len(), 2);
        assert_eq!(back.items[0].kind, SharedItemKind::Text);
        assert_eq!(back.items[1].url.as_deref(), Some("https://pendi.io"));
    }

    #[test]
    fn shared_item_kind_parses_lowercase() {
        let k: SharedItemKind = serde_json::from_str("\"file\"").unwrap();
        assert_eq!(k, SharedItemKind::File);
    }

    #[test]
    fn empty_payload_default() {
        assert!(SharePayload::default().items.is_empty());
    }
}
