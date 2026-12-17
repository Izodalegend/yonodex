use std::process::{Child, Command, Stdio};
use std::sync::Mutex;
use tauri::{AppHandle, Manager};

pub struct IpfsState {
    pub child: Mutex<Option<Child>>,
}

impl IpfsState {
    pub fn new() -> Self {
        Self {
            child: Mutex::new(None),
        }
    }
}

pub fn start(app: &AppHandle) -> Result<(), String> {
    let state = app.state::<IpfsState>();

    // Check if already running
    {
        let guard = state.child.lock().map_err(|e| e.to_string())?;
        if guard.is_some() {
            return Ok(());
        }
    }

    // Resolve path to bundled ipfs.exe
    let resource_dir = app
        .path()
        .resolve("resources/tor/tor", tauri::path::BaseDirectory::Resource)
        .map_err(|e| format!("resolve resource dir: {e}"))?;

    let ipfs_exe = resource_dir.join("ipfs.exe");
    if !ipfs_exe.exists() {
        return Err(format!("ipfs.exe not found at {}", ipfs_exe.display()));
    }

    let mut cmd = Command::new(ipfs_exe);
    cmd.arg("daemon");
    cmd.current_dir(&resource_dir)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());

    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x08000000); // CREATE_NO_WINDOW
    }

    let child = cmd.spawn().map_err(|e| format!("spawn ipfs: {e}"))?;

    let mut guard = state.child.lock().map_err(|e| e.to_string())?;
    *guard = Some(child);

    Ok(())
}
