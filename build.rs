const COMMANDS: &[&str] = &[
    "share_text",
    "share_file",
    "get_pending_shares",
    "read_shared_item",
    "clear_pending_shares",
];

fn main() {
    tauri_plugin::Builder::new(COMMANDS)
        .android_path("android")
        .ios_path("ios")
        .build();
}
