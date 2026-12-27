//! Builder contributions for Christmas in Nooken.

use nooken_plugin_sdk::{
    BuilderCollection, BuilderLayout, BuilderPiece, Event, Input, NoContribution, Plugin, Reply,
    export_plugin,
};

struct Christmas;

impl Plugin for Christmas {
    type Command = NoContribution;
    type Viewer = NoContribution;

    fn on_event(input: Input<'_, NoContribution, NoContribution>) -> Option<Reply> {
        match input.event {
            Event::Enabled => Some(Reply::new().builder_collection(COLLECTION)),
            _ => None,
        }
    }
}

export_plugin!(Christmas);

const COLLECTION: BuilderCollection = BuilderCollection {
    terms: "holiday xmas winter christmas",
    search: &[
        (
            "christmas_tree",
            "fir pine evergreen tinsel ornaments lights",
        ),
        ("gingerbread_house", "gingerbread cookie house home cottage"),
        ("winter_chalet", "snow house home cabin cottage"),
        ("stocking_hearth", "fireplace mantel stockings candles"),
        ("snowman", "snowman snow man"),
        ("snowflake_rug", "carpet mat woven"),
        ("reindeer", "deer animal"),
        ("holiday_gifts", "presents parcels"),
        ("winter_lantern", "lamp street light"),
        ("light_garland", "wall string garland bulbs"),
        ("tabletop_fir", "miniature tree"),
        ("bauble_stand", "baubles ornament balls"),
        ("holiday_cocoa", "chocolate mug marshmallows"),
        ("cookie_plate", "gingerbread biscuits cookies"),
        ("toy_train", "train railway"),
        ("new_year_stars", "new year fireworks sparkler fountain"),
        ("midnight_clock", "new year grandfather clock pendulum"),
    ],
    layouts: &[
        BuilderLayout {
            id: "christmas_square",
            pieces: &[
                piece("christmas_tree", 0.0, 0.0, 0.0),
                piece("gingerbread_house", -5.08, -2.18, 0.17),
                piece("winter_chalet", 5.08, -2.18, -0.17),
                piece("winter_lantern", -3.08, 1.87, 0.12),
                piece("winter_lantern", 3.08, 1.87, -0.12),
                piece("reindeer", -1.69, 1.53, 0.58),
                piece("snowman", 1.76, 1.24, -0.37),
                piece("holiday_gifts", 0.17, 1.51, -0.18),
            ],
        },
        BuilderLayout {
            id: "christmas_cocoa",
            pieces: &[
                piece("snowflake_rug", 0.0, 0.0, 0.0),
                piece("sleigh_sofa", 0.0, -1.12, 0.0),
                piece("yule_table", 0.0, 0.65, 0.0),
                piece("holly_chair", -1.84, -0.11, 1.09),
                mounted("tabletop_fir", -0.59, -0.11, 0.18, 2),
                mounted("cookie_plate", 0.03, 0.07, 0.0, 2),
                mounted("holiday_cocoa", 0.672, 0.186, -0.24, 2),
                mounted("gingerbread", 0.563, -0.223, -0.31, 2),
            ],
        },
        BuilderLayout {
            id: "christmas_eve",
            pieces: &[
                piece("midnight_clock", 0.0, 0.0, 0.0),
                piece("new_year_stars", -1.28, -0.12, 0.0),
                piece("new_year_stars", 1.28, -0.12, 0.0),
                piece("holiday_gifts", 0.22, 0.92, -0.18),
            ],
        },
    ],
};

const fn piece(kind: &'static str, x: f64, z: f64, yaw: f64) -> BuilderPiece {
    BuilderPiece {
        kind,
        x,
        z,
        yaw,
        support: None,
    }
}

const fn mounted(kind: &'static str, x: f64, z: f64, yaw: f64, support: usize) -> BuilderPiece {
    BuilderPiece {
        support: Some(support),
        ..piece(kind, x, z, yaw)
    }
}
