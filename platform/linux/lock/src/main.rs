mod art;
mod auth;
mod marker;
mod route;
mod session;

use std::{env, error::Error, process::ExitCode};

fn run() -> Result<(), Box<dyn Error>> {
    let args: Vec<_> = env::args().skip(1).collect();
    const USAGE: &str = "Usage: nooken-lock [--ready | --boot-lock | --status | --set-provider ID | --preview FILE WIDTH HEIGHT]";
    match args
        .iter()
        .map(String::as_str)
        .collect::<Vec<_>>()
        .as_slice()
    {
        [] | ["--ready"] => route::lock(false, false),
        ["--game-lock"] => route::lock(true, false),
        ["--boot-lock"] => route::lock(false, true),
        ["--help"] => {
            println!("{USAGE}");
            Ok(())
        }
        ["--status"] => {
            println!("{}", serde_json::to_string(&route::status()?)?);
            Ok(())
        }
        ["--set-provider", provider] => route::set(provider),
        ["--native"] => session::run(),
        ["--sway"] => route::sway(),
        ["--preview", path, width, height] => {
            let (width, height) = (width.parse::<u32>()?, height.parse::<u32>()?);
            if !(100..=4096).contains(&width) || !(100..=4096).contains(&height) {
                return Err("Preview dimensions must be between 100 and 4096 pixels.".into());
            }
            let art = art::Art::new()?;
            let mut canvas = art
                .backdrop(width, height, 1.)
                .ok_or("Could not allocate the preview.")?;
            art.prompt(&mut canvas, 1., art::Prompt::Password, 0, false);
            canvas.save_png(path)?;
            Ok(())
        }
        _ => Err(USAGE.into()),
    }
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("nooken-lock: {error}");
            ExitCode::FAILURE
        }
    }
}
