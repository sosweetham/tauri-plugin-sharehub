use tauri::Runtime;
use tauri_plugin_deep_link::DeepLinkExt;
use tauri_plugin_sharehub::SharehubExt;

/// Fetch and print whatever the OS handed us as a share target. The reliable inbound
/// path is exactly this: the share extension / Android intent opens
/// `<scheme>://share`, the deep-link handler fires, and we drain the pending queue.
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
