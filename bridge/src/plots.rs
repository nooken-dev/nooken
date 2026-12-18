//! Suggest open lots without mutating the island. Suggestions leave space to
//! walk around a house, avoid landscaping and keep both sides of doors usable.
//! Final placement always passes the regular validation and revision check.
use super::{ITEMS, Layout, Mat2, Obb, Vec2, outdoors};

pub(super) fn landing(b: Obb) -> Obb {
    Obb {
        center: b.center + b.axes.y_axis * (b.half.y + 0.74),
        half: Vec2::new(0.75, 0.67),
        axes: b.axes,
    }
}
impl Layout {
    pub fn home_plots(&self, area: &str, at: Vec2, yaw: f32) -> Vec<Vec2> {
        let Some(limits) = self.data.dimensions(area) else {
            return Vec::new();
        };
        if !outdoors(area) || !at.is_finite() || !yaw.is_finite() {
            return Vec::new();
        }
        let square = |center, r| Obb {
            center,
            half: Vec2::splat(r),
            axes: Mat2::IDENTITY,
        };
        let mut occupied = vec![square(at, 0.40)];
        for object in self.data.objects.values() {
            if object.area != area || !object.on.is_empty() || !object.holder.is_empty() {
                continue;
            }
            let bounds = object.bounds(true);
            occupied.push(bounds);
            if object.spec().room {
                occupied.push(landing(bounds));
            }
        }
        let mut water = Vec::new();
        let prefix = format!("{area}:");
        for (key, tile) in &self.data.tiles {
            let Some((x, z)) = key.strip_prefix(&prefix).and_then(|c| c.split_once(':')) else {
                continue;
            };
            let (Ok(x), Ok(z)) = (x.parse::<f32>(), z.parse::<f32>()) else {
                continue;
            };
            let cell = square(Vec2::new(x + 0.5, z + 0.5), 0.5);
            match tile["kind"].as_str() {
                Some("water") => water.push(cell),
                Some("path" | "floor") => occupied.push(cell),
                _ => {}
            }
        }
        let axes = Mat2::from_angle(-yaw);
        let [width, depth, _] = ITEMS["house"].size;
        let half = Vec2::new(width, depth) * 0.5;
        let mut candidates = Vec::new();
        for x in -(limits.x as i32)..limits.x as i32 {
            for z in -(limits.y as i32)..limits.y as i32 {
                let center = Vec2::new(x as f32, z as f32);
                let b = Obb { center, half, axes };
                let door = landing(b);
                if (center.abs() + b.span() + 0.33).cmpgt(limits).any()
                    || (door.center.abs() + door.span()).cmpgt(limits).any()
                    || occupied
                        .iter()
                        .any(|&o| b.touches(o, 0.72) || door.touches(o, 0.2))
                    || water
                        .iter()
                        .any(|&o| b.touches(o, 0.32) || door.touches(o, 0.2))
                {
                    continue;
                }
                candidates.push(center);
            }
        }
        // Prefer a short trip to the door and take one suggestion per clearing.
        let doorstep = axes.y_axis * (half.y + 0.74);
        candidates.sort_by_cached_key(|&p| ((p + doorstep).distance_squared(at) * 1000.) as u32);
        let mut selected = Vec::<Vec2>::new();
        for p in candidates {
            if selected.iter().all(|&q| q.distance_squared(p) >= 32.) {
                selected.push(p);
                if selected.len() >= 16 {
                    break;
                }
            }
        }
        selected
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::layout::tests::commit;
    use serde_json::json;

    #[test]
    fn suggestions_validate_with_actual_doors_water_paths_and_a_player() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut land = Layout::default();
        commit(&mut land, root,json!({"put":[{"kind":"house","id":"home","z":-6.0},{"kind":"case","id":"bag1","x":7.0,"z":5.0}],
            "tiles":{"bay:4:-6":{"kind":"water","style":0},"bay:-5:-4":{"kind":"path","style":0}}})).unwrap();
        let before = land.state();
        assert!(land.home_plots("home", Vec2::ZERO, 0.).is_empty());
        assert!(land.home_plots("bogus", Vec2::ZERO, 0.).is_empty());
        assert!(land.home_plots("bay", Vec2::ZERO, f32::NAN).is_empty());
        assert_eq!(ITEMS["house"].size, ITEMS["shop"].size);
        for i in 0..24 {
            let yaw = (i as f32 * 15.0).to_radians();
            let lots = land.home_plots("bay", Vec2::ZERO, yaw);
            assert!(lots.len() >= 4);
            for (idx, p) in lots.iter().enumerate() {
                assert!(p.distance(Vec2::ZERO) > 3.0);
                assert!(p.distance(Vec2::new(4.5, -5.5)) > 2.85);
                assert!(p.distance(Vec2::new(-4.5, -3.5)) > 3.2);
                assert!(lots[..idx].iter().all(|q| p.distance_squared(*q) >= 32.));
                let candidate = json!({"put":[{"kind":"shop","id":"next","x":p.x,"z":p.y,"yaw":yaw}],"player":["bay",0.,0.]});
                land.apply(root, &candidate.to_string(), false).unwrap();
            }
        }
        assert_eq!(before, land.state());
    }

    #[test]
    fn no_lot_is_suggested_on_a_lake() {
        let mut land = Layout::default();
        for x in -19..19 {
            for z in -15..15 {
                land.data
                    .tiles
                    .insert(format!("bay:{x}:{z}"), json!({"kind":"water","style":0}));
            }
        }
        assert!(land.home_plots("bay", Vec2::ZERO, 0.).is_empty());
    }
}
