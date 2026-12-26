use tauri::{Manager, Runtime, Url};
use tauri_plugin_deep_link::DeepLinkExt;
use tauri_plugin_sharehub::SharehubExt;

/// Writes bytes to a file in the app's cache folder and returns its `file://` URL, which is
/// what `shareFile` wants.
#[tauri::command]
fn save_sample<R: Runtime>(
    app: tauri::AppHandle<R>,
    name: String,
    bytes: Vec<u8>,
) -> Result<String, String> {
    // The name comes from the page, so it must not lead out of the folder.
    if std::path::Path::new(&name).file_name() != Some(name.as_ref()) {
        return Err(format!("not a file name: {name}"));
    }
    let dir = app.path().app_cache_dir().map_err(|e| e.to_string())?;
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    let path = dir.join(name);
    std::fs::write(&path, bytes).map_err(|e| e.to_string())?;
    Url::from_file_path(&path)
        .map(String::from)
        .map_err(|()| format!("{} is not an absolute path", path.display()))
}

/// Fetch and print whatever the OS handed us as a share target. On iOS the
/// Share Extension opens `<scheme>://share`, the deep-link handler fires, and this reads the
/// queue. On Android the share itself opens the app, without a deep link.
fn report_pending_shares<R: Runtime>(app: tauri::AppHandle<R>) {
    tauri::async_runtime::spawn(async move {
        match app.share().get_pending_shares().await {
            Ok(payload) => {
                println!(
                    "[sharehub-example] {} pending share item(s):",
                    payload.items.len()
                );
                for item in payload.items {
                    let detail = item.name.or(item.url).or(item.text).unwrap_or_default();
                    println!("[sharehub-example]   - {:?} {detail}", item.kind);
                }
            }
            Err(err) => {
                eprintln!("[sharehub-example] failed to read pending shares: {err}");
            }
        }
    });
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_deep_link::init())
        .plugin(tauri_plugin_sharehub::init())
        .invoke_handler(tauri::generate_handler![save_sample])
        .setup(|app| {
            // On desktop, register the configured custom scheme at runtime so
            // `<scheme>://share` reaches a running instance during development.
            #[cfg(desktop)]
            {
                let _ = app.deep_link().register_all();
            }

            let handle = app.handle().clone();
            app.deep_link().on_open_url(move |event| {
                let urls = event.urls();
                println!("[sharehub-example] deep link opened: {urls:?}");
                // The share extension / intent opens `<scheme>://share`.
                let is_share = urls.iter().any(|url| {
                    url.host_str() == Some("share") || url.path().trim_matches('/') == "share"
                });
                if is_share {
                    report_pending_shares(handle.clone());
                }
            });

            // Also drain anything delivered via a cold-start launch URL.
            report_pending_shares(app.handle().clone());

            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("error while running tauri application");
}
