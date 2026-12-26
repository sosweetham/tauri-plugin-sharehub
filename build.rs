const COMMANDS: &[&str] = &[
    "share_text",
    "share_file",
    "get_pending_shares",
    "read_shared_item",
    "clear_pending_shares",
    // What addPluginListener() in onShare calls. Without them Tauri refuses it.
    "register_listener",
    "remove_listener",
];

fn main() {
    // Without these an edit to the Swift code alone does not rebuild the crate, and the app
    // keeps running the old one. Naming any path turns off Cargo's own watch of the whole
    // package, so the Kotlin code is named too.
    println!("cargo:rerun-if-changed=ios/Sources");
    println!("cargo:rerun-if-changed=ios/Package.swift");
    println!("cargo:rerun-if-changed=android/src");

    tauri_plugin::Builder::new(COMMANDS)
        .android_path("android")
        .ios_path("ios")
        .build();
}
