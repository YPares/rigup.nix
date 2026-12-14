use std::fs;
use std::path::PathBuf;
use std::process::Command;

use anyhow::{Context, Result};
use clap::Parser;
use minijinja::value::{Serde, Value};
use minijinja::{Environment, Error, ErrorKind, UndefinedBehavior};

/// Render a MiniJinja template with optional JSON data.
///
/// Templates can call `shell("command")` to run a command through `sh -c`
/// and inline its output.
#[derive(Parser)]
#[command(name = "minijinja-templater", version, about)]
struct Cli {
    /// Path to the template file
    template: PathBuf,

    /// Path to a JSON file with the template variables
    data: Option<PathBuf>,

    /// Fail when the template references undefined variables
    #[arg(long)]
    strict: bool,

    /// Write the rendered output to this file instead of stdout
    #[arg(short, long)]
    output: Option<PathBuf>,
}

// Run a command through `sh -c` and return its stdout.
// Trailing newlines are stripped, like in shell command substitution, so
// command output can be inlined without introducing unwanted blank lines.
fn shell(command: String) -> std::result::Result<String, Error> {
    let output = Command::new("sh")
        .arg("-c")
        .arg(&command)
        .output()
        .map_err(|err| {
            Error::new(ErrorKind::InvalidOperation, "failed to run shell command").with_source(err)
        })?;

    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr);
        let stderr = stderr.trim_end();
        let details = if stderr.is_empty() {
            String::new()
        } else {
            format!("\n--- stderr ---\n{stderr}")
        };
        return Err(Error::new(
            ErrorKind::InvalidOperation,
            format!(
                "shell command failed ({}): {command}{details}",
                output.status
            ),
        ));
    }

    let mut stdout = String::from_utf8_lossy(&output.stdout).into_owned();
    let len = stdout.trim_end_matches(&['\r', '\n'][..]).len();
    stdout.truncate(len);
    Ok(stdout)
}

fn load_data(path: &Option<PathBuf>) -> Result<Value> {
    match path {
        Some(path) => {
            let raw = fs::read_to_string(path)
                .with_context(|| format!("failed to read data file {}", path.display()))?;
            let json: serde_json::Value = serde_json::from_str(&raw)
                .with_context(|| format!("failed to parse JSON data {}", path.display()))?;
            Ok(Value::from(Serde(json)))
        }
        None => Ok(Value::from(Serde(serde_json::json!({})))),
    }
}

fn main() -> Result<()> {
    let cli = Cli::parse();

    let source = fs::read_to_string(&cli.template)
        .with_context(|| format!("failed to read template {}", cli.template.display()))?;
    let data = load_data(&cli.data)?;

    let mut env = Environment::new();
    if cli.strict {
        env.set_undefined_behavior(UndefinedBehavior::Strict);
    }
    env.add_function("shell", shell);

    let name = cli.template.to_string_lossy();
    let rendered = env
        .render_named_str(&name, &source, data)
        .with_context(|| format!("failed to render template {}", cli.template.display()))?;

    // Match minijinja-cli: Jinja drops one trailing newline from the template
    // source, and the renderer emits exactly one at the end of the output.
    let mut output = rendered;
    output.push('\n');

    match cli.output {
        Some(path) => fs::write(&path, output)
            .with_context(|| format!("failed to write output file {}", path.display()))?,
        None => print!("{output}"),
    }

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::shell;

    #[test]
    fn shell_returns_stdout_with_trailing_newlines_stripped() {
        assert_eq!(
            shell("printf 'hello world\\n\\n'".into()).unwrap(),
            "hello world"
        );
    }

    #[test]
    fn shell_runs_command_through_a_shell() {
        assert_eq!(
            shell("printf 'a\\nb\\n' | sed 's/^/  /'".into()).unwrap(),
            "  a\n  b"
        );
    }

    #[test]
    fn shell_fails_on_non_zero_exit_and_reports_stderr() {
        let err = shell("printf 'boom' >&2; exit 3".into()).unwrap_err();
        let message = err.to_string();
        assert!(message.contains("shell command failed"));
        assert!(message.contains("boom"));
    }
}
