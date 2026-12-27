use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::Mutex;

use serde::de::DeserializeOwned;
use tauri::{
    plugin::{PluginApi, PluginHandle},
    AppHandle, Runtime, WebviewWindow,
};

use crate::models::{
    RawSharePayload, ShareFileOptions, ShareFilePayload, SharePayload, ShareTextOptions,
    ShareTextPayload, SharedItem,
};

#[cfg(target_os = "android")]
const PLUGIN_IDENTIFIER: &str = "app.tauri.sharehub";

#[cfg(target_os = "ios")]
tauri::ios_plugin_binding!(init_plugin_sharehub);

#[allow(clippy::needless_pass_by_value)] // signature required by `lib.rs` plugin setup contract
pub fn init<R: Runtime, C: DeserializeOwned>(
    _app: &AppHandle<R>,
    api: PluginApi<R, C>,
) -> crate::Result<Sharehub<R>> {
    #[cfg(target_os = "android")]
    let handle = api.register_android_plugin(PLUGIN_IDENTIFIER, "SharehubPlugin")?;
    #[cfg(target_os = "ios")]
    let handle = api.register_ios_plugin(init_plugin_sharehub)?;

    Ok(Sharehub {
        handle,
        paths: Mutex::new(HashMap::new()),
        queue: tokio::sync::Mutex::new(()),
    })
}

/// Access to the share APIs.
pub struct Sharehub<R: Runtime> {
    handle: PluginHandle<R>,
    /// Maps a pending item id to the absolute on-disk path the native layer copied
    /// its blob to (App Group container on iOS, `filesDir` on Android). Populated by
    /// `get_pending_shares`; read by `read_shared_item`. The path never crosses the
    /// JS bridge, keeping the file location behind the Rust trust boundary.
    paths: Mutex<HashMap<String, PathBuf>>,
    /// Held during a call that reads or changes the queue, until `paths` agrees with it.
    /// Otherwise a slow read could put back the path of an item that was just removed.
    queue: tokio::sync::Mutex<()>,
}

impl<R: Runtime> Sharehub<R> {
    pub async fn share_text(
        &self,
        _window: WebviewWindow<R>,
        text: String,
        options: ShareTextOptions,
    ) -> crate::Result<()> {
        self.handle
            .run_mobile_plugin_async("shareText", ShareTextPayload { text, options })
            .await
            .map_err(Into::into)
    }

    pub async fn share_file(
        &self,
        _window: WebviewWindow<R>,
        url: String,
        options: ShareFileOptions,
    ) -> crate::Result<()> {
        self.handle
            .run_mobile_plugin_async("shareFile", ShareFilePayload { url, options })
            .await
            .map_err(Into::into)
    }

    pub async fn get_pending_shares(&self) -> crate::Result<SharePayload> {
        let _queue = self.queue.lock().await;
        let raw: RawSharePayload = self
            .handle
            .run_mobile_plugin_async("getPendingShares", serde_json::json!({}))
            .await?;

        let mut map = self.paths.lock().expect("sharehub path map poisoned");
        let mut items = Vec::with_capacity(raw.items.len());
        for it in raw.items {
            if let Some(path) = it.path {
                map.insert(it.id.clone(), PathBuf::from(path));
            }
            items.push(SharedItem {
                id: it.id,
                kind: it.kind,
                text: it.text,
                url: it.url,
                name: it.name,
                mime_type: it.mime_type,
                size: it.size,
            });
        }
        Ok(SharePayload { items })
    }

    pub async fn read_shared_item(&self, id: String) -> crate::Result<Vec<u8>> {
        if let Some(path) = self.lookup_path(&id) {
            return Ok(tokio::fs::read(path).await?);
        }
        // The id -> path map is empty after a fresh launch (the share survived in the
        // App Group, but this process hasn't seen it yet). Refresh from native once,
        // then retry before giving up.
        self.get_pending_shares().await?;
        let path = self.lookup_path(&id).ok_or(crate::Error::ItemNotFound)?;
        Ok(tokio::fs::read(path).await?)
    }

    pub async fn clear_pending_shares(&self) -> crate::Result<()> {
        let _queue = self.queue.lock().await;
        let _: () = self
            .handle
            .run_mobile_plugin_async("clearPendingShares", serde_json::json!({}))
            .await?;
        self.paths
            .lock()
            .expect("sharehub path map poisoned")
            .clear();
        Ok(())
    }

    /// Removes only the items with these ids, so one that arrived in the meantime stays.
    pub async fn remove_pending_shares(&self, ids: Vec<String>) -> crate::Result<()> {
        let _queue = self.queue.lock().await;
        let _: () = self
            .handle
            .run_mobile_plugin_async("clearPendingShares", serde_json::json!({ "ids": ids }))
            .await?;
        self.paths
            .lock()
            .expect("sharehub path map poisoned")
            .retain(|id, _| !ids.contains(id));
        Ok(())
    }

    fn lookup_path(&self, id: &str) -> Option<PathBuf> {
        self.paths
            .lock()
            .expect("sharehub path map poisoned")
            .get(id)
            .cloned()
    }
}
