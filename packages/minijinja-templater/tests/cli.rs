use std::fs;
use std::process::{Command, Output};

use tempfile::tempdir;

fn run(args: &[&str]) -> Output {
    Command::new(env!("CARGO_BIN_EXE_minijinja-templater"))
        .args(args)
        .output()
        .expect("failed to run minijinja-templater")
}

#[test]
fn renders_data_and_shell_output() {
    let dir = tempdir().unwrap();
    let template = dir.path().join("template.md");
    let data = dir.path().join("data.json");

    fs::write(
        &template,
        "name={{ project.name }}\nhelp:\n{{ shell(\"printf 'a\\nb\\n' | sed 's/^/  /'\") }}\n",
    )
    .unwrap();
    fs::write(&data, r#"{"project":{"name":"rigup"}}"#).unwrap();

    let output = run(&[
        "--strict",
        template.to_str().unwrap(),
        data.to_str().unwrap(),
    ]);

    assert!(output.status.success());
    assert_eq!(
        String::from_utf8(output.stdout).unwrap(),
        "name=rigup\nhelp:\n  a\n  b\n"
    );
}

#[test]
fn strict_mode_fails_on_undefined_variables() {
    let dir = tempdir().unwrap();
    let template = dir.path().join("template.md");
    fs::write(&template, "{{ missing }}\n").unwrap();

    let output = run(&["--strict", template.to_str().unwrap()]);

    assert!(!output.status.success());
    assert!(String::from_utf8(output.stderr)
        .unwrap()
        .contains("undefined"));
}

#[test]
fn lenient_mode_renders_undefined_variables_as_empty() {
    let dir = tempdir().unwrap();
    let template = dir.path().join("template.md");
    fs::write(&template, "x{{ missing }}y").unwrap();

    let output = run(&[template.to_str().unwrap()]);

    assert!(output.status.success());
    assert_eq!(String::from_utf8(output.stdout).unwrap(), "xy\n");
}

#[test]
fn shell_failure_fails_rendering() {
    let dir = tempdir().unwrap();
    let template = dir.path().join("template.md");
    fs::write(&template, r#"{{ shell("printf 'boom' >&2; exit 3") }}"#).unwrap();

    let output = run(&[template.to_str().unwrap()]);

    assert!(!output.status.success());
    let stderr = String::from_utf8(output.stderr).unwrap();
    assert!(stderr.contains("shell command failed"));
    assert!(stderr.contains("boom"));
}

#[test]
fn writes_rendered_output_to_file() {
    let dir = tempdir().unwrap();
    let template = dir.path().join("template.md");
    let output_path = dir.path().join("out.md");
    fs::write(&template, "hello").unwrap();

    let output = run(&[
        "-o",
        output_path.to_str().unwrap(),
        template.to_str().unwrap(),
    ]);

    assert!(output.status.success());
    assert!(output.stdout.is_empty());
    assert_eq!(fs::read_to_string(&output_path).unwrap(), "hello\n");
}
