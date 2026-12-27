use tauri::AppHandle;
use tauri::{command, Runtime, WebviewWindow};

use crate::models::{ShareFileOptions, SharePayload, SharePosition, ShareTextOptions};
use crate::SharehubExt;

#[command]
pub async fn share_text<R: Runtime>(
    app_handle: AppHandle<R>,
    window: WebviewWindow<R>,
    text: String,
    mime_type: Option<String>,
    position: Option<SharePosition>,
) -> Result<(), String> {
    app_handle
        .share()
        .share_text(
            window,
            text,
            ShareTextOptions {
                mime_type,
                position,
            },
        )
        .await
        .map_err(|e| e.to_string())
}

#[command]
pub async fn share_file<R: Runtime>(
    app_handle: AppHandle<R>,
    window: WebviewWindow<R>,
    url: String,
    mime_type: Option<String>,
    title: Option<String>,
    position: Option<SharePosition>,
) -> Result<(), String> {
    app_handle
        .share()
        .share_file(
            window,
            url,
            ShareFileOptions {
                mime_type,
                title,
                position,
            },
        )
        .await
        .map_err(|e| e.to_string())
}

// ----- Share IN (receive / share-target) -----

/// Returns the items currently waiting to be consumed (metadata only). Does **not**
/// clear the queue — call [`clear_pending_shares`] once the items are handled.
#[command]
pub async fn get_pending_shares<R: Runtime>(
    app_handle: AppHandle<R>,
) -> Result<SharePayload, String> {
    app_handle
        .share()
        .get_pending_shares()
        .await
        .map_err(|e| e.to_string())
}

/// Reads the raw bytes of a pending `image`/`file` item by id. Returned as a binary
/// IPC response (an `ArrayBuffer` on the JS side) so large blobs avoid base64 bloat.
#[command]
pub async fn read_shared_item<R: Runtime>(
    app_handle: AppHandle<R>,
    id: String,
) -> Result<tauri::ipc::Response, String> {
    app_handle
        .share()
        .read_shared_item(id)
        .await
        .map(tauri::ipc::Response::new)
        .map_err(|e| e.to_string())
}

/// Removes the items with these ids from the queue, or all of them without `ids`, and their
/// copied blobs. Call only after the items have been successfully handled, so a mid-flow
/// crash leaves them for next launch.
#[command]
pub async fn clear_pending_shares<R: Runtime>(
    app_handle: AppHandle<R>,
    ids: Option<Vec<String>>,
) -> Result<(), String> {
    let share = app_handle.share();
    match ids {
        Some(ids) => share.remove_pending_shares(ids).await,
        None => share.clear_pending_shares().await,
    }
    .map_err(|e| e.to_string())
}
