//! Prints a .logarchive a line per entry: time, process, subsystem, words. See README.md.
use macos_unifiedlogs::logarchive::visit_logarchive;
use std::io::Write;
use std::path::Path;

fn main() {
    let archive = std::env::args().nth(1).expect("simlog <system.logarchive>");
    let mut out = std::io::BufWriter::new(std::io::stdout().lock());
    visit_logarchive(Path::new(&archive), |e| {
        let process = e.process.unwrap_or("");
        let name = process.rsplit('/').next().unwrap_or("");
        let words = e.message().to_string().replace('\n', " ");
        let _ = writeln!(out, "{} [{}] {} {}", e.timestamp(), name, e.subsystem.unwrap_or(""), words);
    })
    .expect("not a logarchive");
}
