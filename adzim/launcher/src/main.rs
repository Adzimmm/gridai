//! GridAI's launcher on Windows: what `adzim/app-launcher.zsh` does on the Mac.
//!
//! Installed as `<App>\GridAI.exe` beside the engine (`gridcraft.exe`), `adzim\` (the brain `kraf_otak.py`, its guide
//! `GRIDAI.md`, `build.json`, `gridcraft-cli.exe`) and `tools\` (uv.exe, codex.exe): its own,
//! or the suite's `..\tools` (`tools_dir`). It:
//! 1. keeps GridCraft's settings in `%APPDATA%\GridAI` (GRIDCRAFT_PROFILE_DIR) and the Agent's chat in its `adzim\`,
//!    starts the chat empty,
//!    and, the first time, lets the Agent open workbooks from the home folder and save to `Adzim\GridAI`;
//! 2. puts `tools\` first on PATH, starts the app and waits. The Agent panel starts the brain itself (through
//!    `tools\uv.exe`) and writes its pid to `adzim\brain.pid`; when the app quits, that brain is ended too.
//!
//! `gridcraft-cli mcp` finds the open window by the connection file GridCraft writes in its settings folder; ADZIM_DIR
//! tells it the Agent panel lets it in.
#![cfg_attr(windows, windows_subsystem = "windows")]

use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

/// CREATE_NO_WINDOW: console programs (taskkill, tasklist, powershell) run without a window.
#[cfg(windows)]
fn no_window(c: &mut Command) -> &mut Command {
    use std::os::windows::process::CommandExt;
    c.creation_flags(0x0800_0000)
}
#[cfg(not(windows))]
fn no_window(c: &mut Command) -> &mut Command {
    c
}

/// A message box without any extra crate: PowerShell's.
fn alert(title: &str, text: &str) {
    let ps = format!(
        "Add-Type -AssemblyName PresentationFramework; [System.Windows.MessageBox]::Show('{}', '{}') | Out-Null",
        text.replace('\'', "''"),
        title.replace('\'', "''")
    );
    let _ = no_window(Command::new("powershell.exe").args(["-NoProfile", "-Command", &ps])).status();
}

fn log_file(p: &Path) -> Stdio {
    std::fs::OpenOptions::new().create(true).append(true).open(p).map_or_else(|_| Stdio::null(), Stdio::from)
}

/// Ends this app's brain (the pid the panel wrote), with everything it started (uv → python → claude). Only when that
/// pid is still a uv or python process: a pid left from a crash may belong to something else by now.
fn end_brain(dir: &Path) {
    let pid_file = dir.join("brain.pid");
    let Some(pid) = std::fs::read_to_string(&pid_file).ok().map(|s| s.trim().to_string()).filter(|s| !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit())) else {
        return;
    };
    let image = no_window(Command::new("tasklist").args(["/FI", &format!("PID eq {pid}"), "/FO", "CSV", "/NH"]).stdin(Stdio::null()).stderr(Stdio::null()))
        .output()
        .map(|o| String::from_utf8_lossy(&o.stdout).to_lowercase())
        .unwrap_or_default();
    if image.contains("\"uv.exe\"") || image.contains("\"python") {
        let _ = no_window(Command::new("taskkill").args(["/F", "/T", "/PID", &pid]).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null())).status();
    }
    let _ = std::fs::remove_file(pid_file);
}

/// Whether a GridAI engine from this folder is running: Windows lets nobody open a running program's file for writing. By
/// its file, not its name: an official GridCraft's `gridcraft.exe` elsewhere on the PC is another program.
fn running(engine: &Path) -> bool {
    match std::fs::OpenOptions::new().write(true).open(engine) {
        Err(e) if e.raw_os_error() == Some(32) => true, // ERROR_SHARING_VIOLATION
        // a folder this account can't write to: by the name after all
        Err(e) if e.kind() == std::io::ErrorKind::PermissionDenied => name_running(engine),
        _ => false,
    }
}

/// Whether this app is open from any of its folders. One PC can have it twice (AI Suite's and the app's own setup), and
/// both use the same settings and the same brain: `engines.txt` in `dir` names every engine file that was started.
fn open_anywhere(dir: &Path, engine: &Path) -> bool {
    let list = dir.join("engines.txt");
    let known = std::fs::read_to_string(&list).unwrap_or_default();
    let mut paths: Vec<&str> = known.lines().filter(|l| Path::new(l).is_file()).collect();
    let me = engine.to_string_lossy();
    if !paths.contains(&me.as_ref()) {
        paths.push(&me);
        // whole or not at all: another copy may be reading it
        let new = dir.join(format!("engines.{}.tmp", std::process::id()));
        if std::fs::write(&new, paths.join("\n")).is_ok() && std::fs::rename(&new, &list).is_err() {
            let _ = std::fs::remove_file(&new);
        }
    }
    paths.iter().any(|p| running(Path::new(p)))
}

/// Whether any program with the engine's file name is running.
fn name_running(engine: &Path) -> bool {
    let name = engine.file_name().map(|n| n.to_string_lossy().to_lowercase()).unwrap_or_default();
    no_window(Command::new("tasklist").args(["/FI", &format!("IMAGENAME eq {name}"), "/FO", "CSV", "/NH"]).stdin(Stdio::null()).stderr(Stdio::null()))
        .output()
        .map(|o| String::from_utf8_lossy(&o.stdout).to_lowercase().contains(&format!("\"{name}\"")))
        .unwrap_or(false)
}

/// The folder with uv.exe, codex.exe and the other tools: the app's own `tools\` when it has one (its folder copied
/// alone), else the one the suite's apps share, beside their folders.
fn tools_dir(here: &Path) -> PathBuf {
    let own = here.join("tools");
    match here.parent() {
        Some(suite) if !own.join("uv.exe").is_file() => suite.join("tools"),
        _ => own,
    }
}

fn main() {
    let exe = std::env::current_exe().expect("own path");
    let here = exe.parent().expect("own folder").to_path_buf();
    let app = "GridAI";
    let engine = here.join("gridcraft.exe");

    let base = std::env::var_os("APPDATA").map(PathBuf::from).unwrap_or_else(|| here.clone());
    let data = base.join(app);
    let dir = data.join("adzim");
    let _ = std::fs::create_dir_all(dir.join("inbox"));
    let home = std::env::var_os("USERPROFILE").map(PathBuf::from).unwrap_or_else(|| here.clone());
    let _ = std::fs::create_dir_all(home.join("Adzim").join(app)); // where the Agent puts finished files
    // the Agent's file folders, once (the editor may change them in File › Options › Agents): it opens workbooks from
    // anywhere in the home folder and saves to Adzim\GridAI
    let agents = data.join("agents.json");
    if !agents.exists() {
        let json = |p: &Path| format!("\"{}\"", p.to_string_lossy().replace('\\', "\\\\").replace('"', "\\\""));
        let _ = std::fs::write(&agents, format!("{{\"readRoot\": {}, \"writeRoot\": {}}}", json(&home), json(&home.join("Adzim").join(app))));
    }

    let tools = tools_dir(&here);
    let path = std::env::join_paths(std::iter::once(tools.clone()).chain(std::env::var_os("PATH").iter().flat_map(std::env::split_paths)))
        .unwrap_or_default();
    let mut app_cmd = Command::new(&engine);
    app_cmd
        .args(std::env::args_os().skip(1))
        .env("PATH", &path)
        .env("ADZIM_DIR", &dir)
        .env("ADZIM_TOOLS", &tools)
        .env("ADZIM_APP", app)
        .env("ADZIM_CLI", here.join("adzim").join("gridcraft-cli.exe"))
        .env("GRIDCRAFT_PROFILE_DIR", &data)
        .stdin(Stdio::null())
        .stdout(Stdio::null());

    // a second launch opens its files in a second window (GridCraft hands nothing over); both share the chat, so only the
    // first one starts it empty
    let app_log = dir.join("app.log");
    if !open_anywhere(&dir, &engine) {
        // a brain left from a crash, then a fresh start with an empty chat (the brain clears it when the app quits, too)
        end_brain(&dir);
        let _ = std::fs::write(dir.join("state.json"), r#"{"lines": [], "busy": false, "status": ""}"#);
        let _ = std::fs::write(dir.join("sessions.json"), "{}");
        for f in std::fs::read_dir(dir.join("inbox")).into_iter().flatten().flatten() {
            let _ = std::fs::remove_file(f.path());
        }
        for f in ["clear", "stop", "login", "login_cancel", "logout", "login.json"] {
            let _ = std::fs::remove_file(dir.join(f));
        }
        if app_log.is_file() {
            let _ = std::fs::rename(&app_log, dir.join("app.prev.log"));
        }
    }
    app_cmd.stderr(log_file(&app_log));
    let status = app_cmd.spawn().and_then(|mut c| c.wait());
    if let Err(e) = &status {
        alert(app, &format!("{app} could not start: {e}\n{}", engine.display()));
    }
    // the last window is gone: its brain too (it also notices by itself, within a second). A helper the engine started
    // from its own file may take a moment longer
    let last = (0..10).any(|i| {
        std::thread::sleep(std::time::Duration::from_millis(if i == 0 { 0 } else { 200 }));
        !open_anywhere(&dir, &engine)
    });
    if last {
        end_brain(&dir);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_apps_own_tools_win_over_the_shared_ones() {
        let suite = std::env::temp_dir().join(format!("gridai-tools-test-{}", std::process::id()));
        let app = suite.join("App");
        std::fs::create_dir_all(app.join("tools")).unwrap();
        assert_eq!(tools_dir(&app), suite.join("tools"), "a tools folder without uv.exe is not one");
        std::fs::write(app.join("tools").join("uv.exe"), "").unwrap();
        assert_eq!(tools_dir(&app), app.join("tools"));
        let _ = std::fs::remove_dir_all(&suite);
    }

    #[test]
    fn an_engine_counts_as_running_by_its_file_not_its_name() {
        let dir = std::env::temp_dir().join(format!("gridai-running-test-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        // this test's own program is running; a copy of it with the same name is not
        let me = std::env::current_exe().unwrap();
        let copy = dir.join(me.file_name().unwrap());
        std::fs::copy(&me, &copy).unwrap();
        assert!(running(&me) && !running(&copy));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_second_copy_of_the_app_sees_the_first_one_open() {
        let dir = std::env::temp_dir().join(format!("gridkraf-two-copies-test-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        // this test's own program is the open copy; the other one is a copy of it that does not run
        let me = std::env::current_exe().unwrap();
        let copy = dir.join(me.file_name().unwrap());
        std::fs::copy(&me, &copy).unwrap();
        assert!(!open_anywhere(&dir, &copy), "nothing is open yet");
        assert!(open_anywhere(&dir, &me) && open_anywhere(&dir, &copy));
        let _ = std::fs::remove_dir_all(&dir);
    }
}
