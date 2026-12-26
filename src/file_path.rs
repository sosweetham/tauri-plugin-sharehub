/// The file that `share_file` was given: a `file://` URL, as documented, or a plain path.
/// The system share sheets of macOS and Windows want a path.
pub fn file_path(url: &str) -> crate::Result<std::path::PathBuf> {
    let not_found = || std::io::Error::new(std::io::ErrorKind::NotFound, format!("no file: {url}"));
    let is_url = url
        .get(..7)
        .is_some_and(|start| start.eq_ignore_ascii_case("file://"));
    let path = if is_url {
        tauri::Url::parse(url)
            .ok()
            .and_then(|url| url.to_file_path().ok())
            .ok_or_else(not_found)?
    } else {
        url.into()
    };
    // Windows cannot share a folder this way. macOS can, and some of its documents are folders.
    let can_share = if cfg!(windows) {
        path.is_file()
    } else {
        path.exists()
    };
    if can_share {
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
        let name = format!("sharehub test é {}.txt", std::process::id());
        let file = std::env::temp_dir().join(name);
        std::fs::write(&file, "hi").unwrap();
        let url = tauri::Url::from_file_path(&file).unwrap();
        assert!(url.as_str().contains("%20"));
        assert_eq!(file_path(url.as_str()).unwrap(), file);
        let shouted = url.as_str().replacen("file", "FILE", 1);
        assert_eq!(file_path(&shouted).unwrap(), file);
        assert_eq!(file_path(file.to_str().unwrap()).unwrap(), file);
        std::fs::remove_file(&file).unwrap();
        assert!(file_path(url.as_str()).is_err());
    }
}
