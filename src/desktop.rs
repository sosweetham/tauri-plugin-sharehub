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

// `async` keyword on share_text/share_file is required so `commands.rs` can `.await`
// the call uniformly across platforms; on this stub no await is needed.
impl<R: Runtime> Sharehub<R> {
    #[allow(clippy::unused_async)]
    pub async fn share_text(
        &self,
        _window: WebviewWindow<R>,
        _text: String,
        _options: ShareTextOptions,
    ) -> crate::Result<()> {
        Err(crate::Error::UnsupportedPlatform)
    }

    #[allow(clippy::unused_async)]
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
    #[allow(clippy::unused_async)]
    pub async fn get_pending_shares(&self) -> crate::Result<SharePayload> {
        Ok(SharePayload::default())
    }

    #[allow(clippy::unused_async)]
    pub async fn read_shared_item(&self, _id: String) -> crate::Result<Vec<u8>> {
        Err(crate::Error::ItemNotFound)
    }

    #[allow(clippy::unused_async)]
    pub async fn clear_pending_shares(&self) -> crate::Result<()> {
        Ok(())
    }

    #[allow(clippy::unused_async)]
    pub async fn remove_pending_shares(&self, _ids: Vec<String>) -> crate::Result<()> {
        Ok(())
    }
}
