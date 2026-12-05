//! The server's log: one line per event on stderr.

/// Writes one log line to stderr (systemd's journal, launchd's log file or the Windows task's
/// log), with control characters escaped so a client-chosen name cannot forge log lines.
pub fn log(message: &str) {
    let mut clean = String::with_capacity(message.len());
    for c in message.chars() {
        if c.is_control() {
            clean.extend(c.escape_default());
        } else {
            clean.push(c);
        }
    }
    eprintln!("{} {clean}", crate::time::timestamp(crate::time::unix_now()));
}
