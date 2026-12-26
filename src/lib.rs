use tauri::{
    plugin::{Builder, TauriPlugin},
    Manager, Runtime,
};

pub use models::*;

#[cfg(all(desktop, not(target_os = "macos"), not(target_os = "windows")))]
mod desktop;
#[cfg(target_os = "macos")]
mod macos;
#[cfg(mobile)]
mod mobile;
#[cfg(target_os = "windows")]
mod windows;

mod commands;
mod error;
#[cfg(any(target_os = "macos", target_os = "windows", test))]
mod file_path;
mod models;

pub use error::{Error, Result};

#[cfg(all(desktop, not(target_os = "macos"), not(target_os = "windows")))]
use desktop::Sharehub;
#[cfg(target_os = "macos")]
use macos::Sharehub;
#[cfg(mobile)]
use mobile::Sharehub;
#[cfg(target_os = "windows")]
use windows::Sharehub;

/// Extensions to [`tauri::App`], [`tauri::AppHandle`], [`tauri::WebviewWindow`], [`tauri::Webview`] and [`tauri::Window`] to access the share APIs.
pub trait SharehubExt<R: Runtime> {
    fn share(&self) -> &Sharehub<R>;
}

impl<R: Runtime, T: Manager<R>> crate::SharehubExt<R> for T {
    fn share(&self) -> &Sharehub<R> {
        self.state::<Sharehub<R>>().inner()
    }
}

/// Initializes the plugin.
#[must_use]
pub fn init<R: Runtime>() -> TauriPlugin<R> {
    Builder::new("sharehub")
        .invoke_handler(tauri::generate_handler![
            commands::share_text,
            commands::share_file,
            commands::get_pending_shares,
            commands::read_shared_item,
            commands::clear_pending_shares
        ])
        .setup(|app, api| {
            #[cfg(mobile)]
            let share = mobile::init(app, api)?;
            #[cfg(all(desktop, not(target_os = "macos"), not(target_os = "windows")))]
            let share = desktop::init(app, api)?;
            #[cfg(target_os = "macos")]
            let share = macos::init(app, api)?;
            #[cfg(target_os = "windows")]
            let share = windows::init(app, api)?;
            app.manage(share);
            Ok(())
        })
        .build()
}
