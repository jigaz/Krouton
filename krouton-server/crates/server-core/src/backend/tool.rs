//! Running the outside tools a backend drives: streaming their output line by line, capturing a
//! short command's output, and turning a mastering tool's exit into a result.

use crate::disc::MasterRequest;
use std::fs;
use std::io::{self, Read};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc;
use std::time::Duration;

/// One line of tool output. Tools that redraw a progress line with `\r` produce a line per redraw.
#[derive(Debug)]
pub enum ToolEvent {
    Line(String),
    Exited(Option<i32>),
}

/// Runs `command`, streaming stdout and stderr lines to `on_line`, killing the child if `cancel`
/// is set. Returns the exit code (`None` if killed by a signal or cancelled).
pub fn run_streaming(
    mut command: Command,
    cancel: &AtomicBool,
    on_line: &mut dyn FnMut(&str),
) -> io::Result<Option<i32>> {
    command.stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::piped());
    let mut child = command.spawn()?;
    let (tx, rx) = mpsc::channel::<String>();
    let mut readers = Vec::new();
    if let Some(out) = child.stdout.take() {
        let tx = tx.clone();
        readers.push(std::thread::spawn(move || split_lines(out, &tx)));
    }
    if let Some(err) = child.stderr.take() {
        let tx = tx.clone();
        readers.push(std::thread::spawn(move || split_lines(err, &tx)));
    }
    drop(tx);
    let status = loop {
        match rx.recv_timeout(Duration::from_millis(200)) {
            Ok(line) => on_line(&line),
            Err(mpsc::RecvTimeoutError::Timeout) => {}
            Err(mpsc::RecvTimeoutError::Disconnected) => {
                // Both pipes closed: the child is exiting.
                break child.wait()?;
            }
        }
        if cancel.load(Ordering::SeqCst) {
            let _ = child.kill();
            let _ = child.wait();
            // Not joining the readers: a grandchild may still hold the pipes open. They end on
            // their own when the last writer goes away.
            return Ok(None);
        }
        if let Some(status) = child.try_wait()? {
            // Drain whatever is still buffered in the pipes.
            for r in readers.drain(..) {
                let _ = r.join();
            }
            while let Ok(line) = rx.try_recv() {
                on_line(&line);
            }
            break status;
        }
    };
    for r in readers {
        let _ = r.join();
    }
    Ok(status.code())
}

/// Runs a short command and returns its combined output (for discovery and status queries).
pub fn run_captured(mut command: Command) -> io::Result<(Option<i32>, String)> {
    let output = command.stdin(Stdio::null()).output()?;
    let mut text = String::from_utf8_lossy(&output.stdout).into_owned();
    text.push_str(&String::from_utf8_lossy(&output.stderr));
    Ok((output.status.code(), text))
}

fn split_lines(mut reader: impl Read, tx: &mpsc::Sender<String>) {
    let mut buf = [0u8; 4096];
    let mut line = Vec::new();
    loop {
        match reader.read(&mut buf) {
            Ok(0) | Err(_) => break,
            Ok(n) => {
                for &b in buf.get(..n).unwrap_or_default() {
                    if b == b'\n' || b == b'\r' {
                        if !line.is_empty() {
                            let _ = tx.send(String::from_utf8_lossy(&line).into_owned());
                            line.clear();
                        }
                    } else if line.len() < 4096 {
                        line.push(b);
                    }
                }
            }
        }
    }
    if !line.is_empty() {
        let _ = tx.send(String::from_utf8_lossy(&line).into_owned());
    }
}

/// Parses the first `NN.N%` or `NN%` token in `line` as a 0…1 fraction.
#[must_use]
pub fn first_percent(line: &str) -> Option<f64> {
    let end = line.find('%')?;
    let head = line.get(..end)?;
    let start = head.rfind(|c: char| !(c.is_ascii_digit() || c == '.')).map_or(0, |i| i + 1);
    let value: f64 = head.get(start..)?.parse().ok()?;
    (0.0..=100.0).contains(&value).then_some(value / 100.0)
}

/// A tool's error lines, plus its last few lines of any kind for when it fails without one.
#[derive(Debug, Default)]
pub struct ToolOutput {
    errors: Vec<String>,
    tail: std::collections::VecDeque<String>,
}

impl ToolOutput {
    /// Records one line of the tool's output; `is_error` marks it as one to show the user.
    pub fn record_line(&mut self, line: &str, is_error: bool) {
        let line = line.trim();
        if line.is_empty() {
            return;
        }
        if is_error {
            self.errors.push(line.to_owned());
        }
        if self.tail.len() == 3 {
            self.tail.pop_front();
        }
        self.tail.push_back(line.to_owned());
    }

    /// The error lines, or the last three lines if the tool printed none.
    #[must_use]
    pub fn into_messages(self) -> Vec<String> {
        if self.errors.is_empty() { self.tail.into() } else { self.errors }
    }
}

/// Turns a tool's exit into a result, checking that the image really exists and is non-empty.
///
/// # Errors
/// `Cancelled`, the tool's error lines, or a missing image.
pub fn check_tool_result(
    request: &MasterRequest<'_>,
    code: Option<i32>,
    errors: Vec<String>,
    tool: &str,
) -> Result<(), String> {
    if request.cancel.load(Ordering::SeqCst) {
        let _ = fs::remove_file(request.output);
        return Err("Cancelled".into());
    }
    if code != Some(0) {
        let _ = fs::remove_file(request.output);
        return Err(if errors.is_empty() {
            format!("{tool} could not build the disc (exit {})", code.map_or("signal".into(), |c| c.to_string()))
        } else {
            errors.join(" | ")
        });
    }
    match fs::metadata(request.output) {
        Ok(m) if m.len() >= 18 * 2048 => Ok(()),
        _ => Err(format!("{tool} finished but wrote no image")),
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod tests {
    use super::*;

    #[test]
    fn percent_tokens() {
        assert_eq!(first_percent("xorriso : UPDATE : Writing:  1234s  12.5%  fifo 100%"), Some(0.125));
        assert_eq!(first_percent("fifo 100%"), Some(1.0));
        assert_eq!(first_percent("no percent"), None);
        assert_eq!(first_percent("250%"), None);
    }

    #[cfg(unix)]
    #[test]
    fn run_tool_streams_lines_and_cancels() {
        let mut lines = Vec::new();
        let mut cmd = Command::new("sh");
        cmd.args(["-c", "printf 'a\\rb\\nc\\n'; printf 'err\\n' >&2; exit 3"]);
        let code = run_streaming(cmd, &AtomicBool::new(false), &mut |l| lines.push(l.to_owned())).unwrap();
        assert_eq!(code, Some(3));
        lines.sort();
        assert_eq!(lines, ["a", "b", "c", "err"]);

        let cancel = AtomicBool::new(true);
        let mut cmd = Command::new("sh");
        cmd.args(["-c", "sleep 30"]);
        let started = std::time::Instant::now();
        assert_eq!(run_streaming(cmd, &cancel, &mut |_| {}).unwrap(), None);
        assert!(started.elapsed() < Duration::from_secs(5));
    }
}
