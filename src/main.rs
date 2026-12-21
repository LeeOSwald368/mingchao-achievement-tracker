//! wuwa — 鸣潮成就合集自动拉取 + 进度标注工具（Rust, std-only）

mod commands;
mod dashboard;
mod enemy;
mod fetch;
mod json;
mod model;
mod util;

use std::process::ExitCode;

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let code = match dispatch(&args) {
        Ok(code) => code,
        Err(msg) => {
            eprintln!("错误：{msg}");
            1
        }
    };
    ExitCode::from(code as u8)
}

fn dispatch(args: &[String]) -> Result<i32, String> {
    let Some(cmd) = args.first().map(|s| s.as_str()) else {
        print!("{}", commands::help_text());
        return Ok(0);
    };
    let rest = &args[1..];
    match cmd {
        "help" | "-h" | "--help" => {
            print!("{}", commands::help_text());
            Ok(0)
        }
        "version" | "-V" | "--version" => {
            println!("wuwa {}", env!("CARGO_PKG_VERSION"));
            Ok(0)
        }
        "update" | "pull" | "sync" => commands::cmd_update(rest),
        "list" | "ls" => commands::cmd_list(rest),
        "done" => commands::cmd_set_status(rest, "done"),
        "doing" => commands::cmd_set_status(rest, "doing"),
        "todo" | "undone" => commands::cmd_set_status(rest, "todo"),
        "note" => commands::cmd_note(rest),
        "stats" => commands::cmd_stats(rest),
        "export" => commands::cmd_export(rest),
        "dashboard" | "web" => commands::cmd_dashboard(rest),
        "enemies" | "enemy" => commands::cmd_enemies(rest),
        other => Err(format!("未知命令「{other}」，运行 `wuwa help` 查看用法")),
    }
}
