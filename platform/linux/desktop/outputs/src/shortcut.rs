//! Dedicated Sway hotkeys produce the same messages as the in-game display controls.

use std::collections::BTreeMap;
use std::ffi::OsStr;
use std::io;

use serde_json::{Value, json};

use crate::seat::{Output, Owner, Seat};

/// Physical screen directions used by the four dedicated app-transfer shortcuts.
#[derive(Clone, Copy)]
pub(crate) enum Direction {
    /// Lower horizontal center.
    Left,
    /// Higher horizontal center.
    Right,
    /// Lower vertical center.
    Up,
    /// Higher vertical center.
    Down,
}

impl Direction {
    /// Compare forward candidates by Manhattan distance and then literal connector name.
    fn adjacent<'seat>(self, seat: &'seat Seat, origin: &Output) -> Option<&'seat str> {
        let [start_horizontal, start_vertical] = origin.rect.doubled_center();
        seat.outputs
            .iter()
            .filter_map(|target| {
                let [horizontal, vertical] = target.rect.doubled_center();
                let across = horizontal - start_horizontal;
                let down = vertical - start_vertical;
                let forward = match self {
                    Self::Left => -across,
                    Self::Right => across,
                    Self::Up => -down,
                    Self::Down => down,
                };
                (forward > 0).then_some((across.abs() + down.abs(), target.name()))
            })
            .min()
            .map(|(_, name)| name)
    }
}

/// Only recognized CLI spellings can produce a game command.
pub(crate) enum Shortcut<'argument> {
    /// Supply a full adjacency table since the game owns the actual focused app.
    Move(Direction),
    /// Open the launcher on the focused display.
    Apps,
    /// Select a workspace or carry the focused application to it.
    Workspace {
        /// One-based workspace number.
        index: u8,
        /// Whether the application follows.
        moving: bool,
    },
    /// Close the focused application.
    Close,
    /// Ask the game to move the island to a named output.
    Play(&'argument str),
}

impl<'argument> Shortcut<'argument> {
    /// Unknown keys and malformed workspace numbers are ignored by the dedicated launcher.
    pub(crate) fn parse(command: &OsStr, argument: &'argument OsStr) -> Option<Self> {
        let command = command.to_str()?;
        Some(match command {
            "move" => Self::Move(match argument.to_str()? {
                "left" => Direction::Left,
                "right" => Direction::Right,
                "up" => Direction::Up,
                "down" => Direction::Down,
                _ => return None,
            }),
            "apps-focused" => Self::Apps,
            "workspace-number" | "move-workspace" => {
                let [b'1', digit @ b'1'..=b'4'] = argument.as_encoded_bytes() else {
                    return None;
                };
                Self::Workspace {
                    index: digit - b'0',
                    moving: command == "move-workspace",
                }
            }
            "close-app" => Self::Close,
            "play" => Self::Play(argument.to_str()?),
            _ => return None,
        })
    }

    /// Resolve a key against the current seat. Never queue an action for an absent game.
    ///
    /// # Errors
    /// Returns IPC failures when restoring a hidden game workspace before a play request.
    pub(crate) fn route(self, seat: &Seat, mut command: impl FnMut(&str) -> io::Result<bool>) -> io::Result<Option<Value>> {
        let Some(game) = seat.windows().into_iter().find(|window| window.owner == Owner::Game) else {
            return Ok(None);
        };
        let focused = || seat.outputs.iter().find(|output| output.focused).map(Output::name);
        Ok(match self {
            Self::Move(direction) => {
                let targets: BTreeMap<_, _> = seat
                    .outputs
                    .iter()
                    .filter_map(|origin| Some((origin.name(), direction.adjacent(seat, origin)?)))
                    .collect();
                Some(json!({"action":"app", "targets":targets}))
            }
            Self::Apps => focused().map(|name| json!({"action":"dock", "output":name, "key":"open-apps"})),
            Self::Workspace { index, moving } => {
                focused().map(|name| json!({"action":"workspace", "output":name, "index":index, "move":moving}))
            }
            Self::Close => focused().map(|name| json!({"action":"close-app", "output":name})),
            Self::Play(name) => {
                let Some(target) = seat.output(name) else { return Ok(None) };
                if seat
                    .output(game.output)
                    .is_some_and(|current| current.workspace.as_deref() != Some(game.workspace))
                {
                    command(&game.focus())?;
                }
                Some(json!({"action":"play", "output":target.name()}))
            }
        })
    }
}
