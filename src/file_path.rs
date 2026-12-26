/// The file that `share_file` was given: a `file://` URL, as documented, or a plain path.
/// The system share sheets of macOS and Windows want a path.
pub fn file_path(url: &str) -> crate::Result<std::path::PathBuf> {
    let not_found = || std::io::Error::new(std::io::ErrorKind::NotFound, format!("no file: {url}"));
    let path = if url.starts_with("file:") {
        tauri::Url::parse(url)
            .ok()
            .and_then(|url| url.to_file_path().ok())
            .ok_or_else(not_found)?
    } else {
        url.into()
    };
    if path.exists() {
        Ok(path)
    } else {
        Err(not_found().into())
    }
}

#[cfg(test)]
mod tests {
    #![allow(clippy::unwrap_used)]
    use super::file_path;

    #[test]
    fn file_path_takes_urls_and_paths() {
        let file = std::env::temp_dir().join("sharehub test é.txt");
        std::fs::write(&file, "hi").unwrap();
        let url = tauri::Url::from_file_path(&file).unwrap();
        assert!(url.as_str().contains("%20"));
        assert_eq!(file_path(url.as_str()).unwrap(), file);
        assert_eq!(file_path(file.to_str().unwrap()).unwrap(), file);
        std::fs::remove_file(&file).unwrap();
        assert!(file_path(url.as_str()).is_err());
    }
}
