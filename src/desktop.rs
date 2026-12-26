use serde::de::DeserializeOwned;
use tauri::{plugin::PluginApi, AppHandle, Runtime, WebviewWindow};

use crate::models::{ShareFileOptions, SharePayload, ShareTextOptions};

#[allow(clippy::unnecessary_wraps)] // signature required by `lib.rs` plugin setup contract
pub fn init<R: Runtime, C: DeserializeOwned>(
    app: &AppHandle<R>,
    _api: PluginApi<R, C>,
) -> crate::Result<Sharehub<R>> {
    Ok(Sharehub(app.clone()))
}

/// Access to the share APIs.
pub struct Sharehub<R: Runtime>(AppHandle<R>);

// Nothing to wait for here, but `commands.rs` awaits these on every platform. Newer clippy
// versions use the second name.
#[allow(unknown_lints, clippy::unused_async, clippy::unused_async_trait_impl)]
impl<R: Runtime> Sharehub<R> {
    pub async fn share_text(
        &self,
        _window: WebviewWindow<R>,
        _text: String,
        _options: ShareTextOptions,
    ) -> crate::Result<()> {
        Err(crate::Error::UnsupportedPlatform)
    }

    pub async fn share_file(
        &self,
        _window: WebviewWindow<R>,
        _url: String,
        _options: ShareFileOptions,
    ) -> crate::Result<()> {
        Err(crate::Error::UnsupportedPlatform)
    }

    // Receiving shares has no standard desktop-Linux mechanism yet: report an empty
    // queue so a `/share`-style UI can render a graceful "nothing pending" state.
    pub async fn get_pending_shares(&self) -> crate::Result<SharePayload> {
        Ok(SharePayload::default())
    }

    pub async fn read_shared_item(&self, _id: String) -> crate::Result<Vec<u8>> {
        Err(crate::Error::ItemNotFound)
    }

    pub async fn clear_pending_shares(&self) -> crate::Result<()> {
        Ok(())
    }

    pub async fn remove_pending_shares(&self, _ids: Vec<String>) -> crate::Result<()> {
        Ok(())
    }
}
