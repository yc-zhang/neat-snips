use std::{
    ffi::{CStr, OsStr, c_char},
    fs::{self, OpenOptions},
    io::{self, Write},
    os::unix::{ffi::OsStrExt, fs::OpenOptionsExt},
    path::Path,
};

fn write_new(path: &Path, png: &[u8]) -> io::Result<()> {
    // Reserve the name atomically, even when another process is saving too.
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(path)?;
    if let Err(err) = file.write_all(png).and_then(|_| file.sync_all()) {
        let _ = fs::remove_file(path);
        return Err(err);
    }
    Ok(())
}
fn save(path: &Path, stem: Option<&str>, png: &[u8]) -> io::Result<()> {
    let Some(stem) = stem else {
        return write_new(path, png);
    };
    for index in 0..10000 {
        let name = if index == 0 {
            format!("{stem}.png")
        } else {
            format!("{stem}-{index}.png")
        };
        match write_new(&path.join(name), png) {
            Err(e) if e.kind() == io::ErrorKind::AlreadyExists => continue,
            result => return result,
        }
    }
    Err(io::ErrorKind::AlreadyExists.into())
}

#[unsafe(no_mangle)]
extern "C" fn save_png(
    path: *const c_char,
    stem: *const c_char,
    bytes: *const u8,
    len: usize,
) -> i32 {
    // Pointers are borrowed from NSURL/NSString and NSData until this synchronous call returns.
    let path = Path::new(OsStr::from_bytes(
        unsafe { CStr::from_ptr(path) }.to_bytes(),
    ));
    let name = (!stem.is_null()).then(|| unsafe { CStr::from_ptr(stem) }.to_string_lossy());
    let png = unsafe { std::slice::from_raw_parts(bytes, len) };
    match save(path, name.as_deref(), png) {
        Ok(()) => 0,
        Err(e) if e.kind() == io::ErrorKind::AlreadyExists => 1,
        Err(_) => 2,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn never_replace_existing_files() {
        let dir = std::env::temp_dir().join(format!("snips-{}", std::process::id()));
        fs::create_dir(&dir).unwrap();
        assert!(save(&dir.join("missing"), Some("只截图"), b"a").is_err());
        save(&dir, Some("只截图"), b"first").unwrap();
        save(&dir, Some("只截图"), b"second").unwrap();
        assert!(save(&dir.join("只截图.png"), None, b"third").is_err());
        assert_eq!(fs::read(dir.join("只截图.png")).unwrap(), b"first");
        assert_eq!(fs::read(dir.join("只截图-1.png")).unwrap(), b"second");
        fs::remove_dir_all(dir).unwrap();
    }
}
