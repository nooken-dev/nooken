//! Input, fitting and configure regressions exercised without a running Godot instance.

use godot::builtin::{Rect2, Rect2i, Vector2, Vector2i};
use godot::classes::input::CursorShape;

use super::LandsideWindowInteraction;
use super::frame::{Chrome, Fit, Frame, Output, Retain, Style};
use super::pointer::Presentation;
use super::resize::{Backend, Client};

mod gestures;

/// A desktop with a cropped client and visible title controls.
fn window(backend: Backend) -> (Frame, Client) {
    let mut client = Client::default();
    client.backend = backend;
    client.received(Vector2i::new(326, 235), Rect2i::from_components(3, 32, 320, 200), true);
    let mut frame = Frame {
        style: Style {
            grip: 8.0,
            title: Vector2::new(28.0, 32.0),
            show_title: true,
            border: 4.0,
            radius: 12.0,
            fraction: 0.8,
        },
        output: Output {
            density: Vector2::ONE,
            chrome: Chrome::Managed,
            design_width: 256.0,
            ..Output::default()
        },
        ..Frame::default()
    };
    frame.fit(&layout(), &mut client);
    (frame, client)
}

/// Physical work area with both a left margin and a top dock reservation.
fn layout() -> Fit {
    Fit {
        room: Rect2::from_components(10.0, 80.0, 1280.0, 720.0),
        saved: Some(Vector2::new(87.0, 125.0)),
        retain: Retain::None,
        actual: false,
        visible: true,
    }
}

/// Present an unanimated frame for exact pixel comparisons.
fn presented(frame: &Frame) -> Presentation {
    Presentation {
        bounds: frame.bounds,
        display: frame.display,
    }
}

#[test]
fn floating_frames_keep_the_native_crop_and_clamp_saved_positions() {
    let (mut frame, mut client) = window(Backend::Deferred);
    assert_eq!(frame.bounds, Rect2::from_components(87.0, 125.0, 328.0, 236.0));
    assert_eq!(frame.display, Rect2::from_components(91.0, 157.0, 320.0, 200.0));
    assert_eq!(frame.client_size(frame.bounds, client.inset()), client.full);
    frame.place(Vector2::new(-200.0, 1080.0));
    assert_eq!(frame.bounds.position, Vector2::new(10.0, 564.0));
    frame.output.centered = true;
    frame.output.density = Vector2::new(1.0, 1.75);
    frame.fit(&layout(), &mut client);
    assert_eq!(frame.bounds.center(), frame.room.center());
    assert_eq!(frame.header.to_bits(), 32.0_f32.to_bits());
}

#[test]
fn title_hint_respects_density_and_the_last_visible_border_pixel() {
    let (mut frame, _) = window(Backend::Nested);
    frame.output.density = Vector2::new(1.5, 2.0);
    let within = (frame.bounds.position + Vector2::new(120.0, frame.border + 7.0)) / frame.output.density;
    assert!(!frame.title_hover(within, 8.0));
    frame.header = 0.0;
    assert!(frame.title_hover(within, 8.0));
    assert!(!frame.title_hover(within + Vector2::new(0.0, 0.5), 8.0));
    assert!(!frame.title_hover(Vector2::ZERO, 8.0));
}

#[test]
fn a_centered_panel_uses_the_whole_monitor_origin_in_fullscreen() {
    let (mut frame, mut client) = window(Backend::Nested);
    frame.output.centered = true;
    frame.output.chrome = Chrome::Fullscreen;
    frame.output.allocated = Rect2::from_components(0.0, 0.0, 1600.0, 960.0);
    let mut request = layout();
    request.room = Rect2::from_components(10.0, 72.0, 1580.0, 878.0);
    frame.fit(&request, &mut client);
    assert_eq!(frame.bounds, frame.output.allocated);
    frame.output.chrome = Chrome::Managed;
    frame.output.allocated = Rect2::default();
    frame.fit(&request, &mut client);
    assert_eq!(frame.bounds.center(), request.room.center());
}

#[test]
fn fixed_letterboxing_does_not_stretch_a_small_client_or_repeat_a_configure() {
    let (mut frame, mut client) = window(Backend::Nested);
    frame.output.allocated = Rect2::from_components(12.0, 33.0, 721.0, 401.0);
    assert_eq!(frame.fit(&layout(), &mut client), Some(Vector2i::new(719, 400)));
    assert_eq!(frame.display, Rect2::from_components(212.0, 147.0, 320.0, 200.0));
    assert_eq!(frame.fit(&layout(), &mut client), None);
    frame.place(Vector2::new(-218.0, 12.0));
    assert_eq!(frame.display.position, Vector2::new(-18.0, 126.0));
    client.invalidate();
    assert!(frame.fit(&layout(), &mut client).is_some());
    frame.output.allocated.size = Vector2::new(9200.0, 5250.0);
    assert_eq!(frame.fit(&layout(), &mut client), Some(Vector2i::new(8192, 4320)));
}

#[test]
fn configure_timeout_only_silences_an_automatic_resize_that_still_fits() {
    for (buffer, clipped, manual, live) in [
        (true, false, false, false),
        (false, false, false, false),
        (true, true, false, false),
        (true, false, true, false),
        (true, false, false, true),
    ] {
        let (mut frame, mut client) = window(Backend::Nested);
        frame.output.allocated = Rect2::from_components(12.0, 33.0, 721.0, 401.0);
        let target = frame.fit(&layout(), &mut client).unwrap();
        if clipped {
            frame.display.position = frame.bounds.end();
        }
        if manual {
            client.invalidate();
        }
        client.accepted(target, live, 0);
        let expired = client.expire(1801, &frame, buffer).unwrap();
        assert_eq!(expired.warn, !buffer || clipped || manual || live);
        assert_eq!(client.requested(), None);
    }
}

#[test]
fn tiling_predicts_only_a_confirmed_nested_configure_and_falls_back_on_timeout() {
    for backend in [Backend::Nested, Backend::Deferred, Backend::Mac] {
        let (mut frame, mut client) = window(backend);
        frame.output.allocated = Rect2::from_components(12.0, 33.0, 721.0, 401.0);
        let target = frame.fit(&layout(), &mut client).unwrap();
        let native = frame.display;
        assert_eq!(frame.display_for(&client), native);
        client.accepted(target, false, 0);
        let projected = if backend == Backend::Nested {
            frame.content(frame.bounds)
        } else {
            native
        };
        assert_eq!(frame.display_for(&client), projected);
        frame.place(Vector2::new(-120.0, 0.0));
        assert_eq!(frame.display_for(&client).size, projected.size);
        if backend == Backend::Nested {
            assert_eq!(client.expire(1800, &frame, true), None);
            assert!(client.expire(1801, &frame, true).is_some_and(|action| !action.warn && action.refit));
            assert_eq!(frame.display_for(&client), frame.display);
            assert_ne!(frame.display, frame.content(frame.bounds));
            assert_eq!(frame.fit(&layout(), &mut client), None);
        }
    }
}

#[test]
fn accepting_a_tile_does_not_move_its_contents_and_client_constraints_still_apply() {
    let (mut frame, mut client) = window(Backend::Nested);
    frame.output.allocated = Rect2::from_components(12.0, 33.0, 721.0, 401.0);
    let pixels = frame.fit(&layout(), &mut client).unwrap();
    client.accepted(pixels, false, 0);
    let visible = frame.display_for(&client);
    let cropped = Rect2i::new(client.source.position, pixels - client.inset());
    client.received(pixels, cropped, true);
    assert_eq!(frame.fit(&layout(), &mut client), None);
    assert_eq!(frame.display_for(&client), visible);
    frame.output.allocated = Rect2::from_components(0.0, 0.0, 1200.0, 640.0);
    let larger = frame.fit(&layout(), &mut client).unwrap();
    client.accepted(larger, false, 100);
    assert_eq!(frame.display_for(&client), frame.content(frame.bounds));
    client.received(Vector2i::new(520, 340), Rect2i::from_components(3, 32, 514, 305), true);
    assert_eq!(frame.fit(&layout(), &mut client), None);
    assert_eq!(frame.display_for(&client).size, Vector2::new(514.0, 305.0));
    client.resizable = false;
    client.accepted(larger, false, 110);
    assert_eq!(frame.display_for(&client), frame.display);
}

#[test]
fn reversing_a_configure_before_the_first_reply_never_exposes_a_stale_inset() {
    let (mut frame, mut client) = window(Backend::Nested);
    let original = client.full;
    let source = client.source;
    let tile = frame.bounds;
    frame.output.allocated = layout().room;
    let larger = frame.fit(&layout(), &mut client).unwrap();
    client.accepted(larger, false, 10);
    frame.output.allocated = tile;
    assert_eq!(frame.fit(&layout(), &mut client), Some(original));
    assert!(client.needs_request(original, false, false));
    client.accepted(original, false, 20);
    client.received(larger, Rect2i::new(source.position, larger - client.inset()), true);
    assert_eq!(frame.fit(&layout(), &mut client), None);
    assert_eq!(client.requested(), Some(original));
    assert_eq!(frame.display_for(&client), frame.content(tile));
    client.received(original, source, true);
    assert_eq!(frame.fit(&layout(), &mut client), None);
    assert_eq!(client.requested(), None);
    assert_eq!(frame.display_for(&client), frame.content(tile));
}

#[test]
fn tiny_tiles_reserve_a_pixel_for_the_client_before_drawing_decorations() {
    let (mut frame, mut client) = window(Backend::Nested);
    for width in 1..=64 {
        for height in 1..=64 {
            frame.output.allocated = Rect2::new(Vector2::ZERO, Vector2i::new(width, height).to_vector2());
            frame.fit(&layout(), &mut client);
            let content = frame.content(frame.bounds);
            assert!(content.has_area() && frame.display.has_area());
            assert!(frame.display.position.x >= content.position.x && frame.display.position.y >= content.position.y);
            assert!(frame.display.end().x <= content.end().x && frame.display.end().y <= content.end().y);
            assert!(frame.radius * 2.0 <= frame.bounds.size.x.min(frame.bounds.size.y));
        }
    }
    frame.output.allocated.size = Vector2::ONE;
    client.invalidate();
    assert_eq!(frame.fit(&layout(), &mut client), Some(Vector2i::new(64, 64)));
}

#[test]
fn preview_cropping_preserves_the_top_left_source_and_fullscreen_hides_all_chrome() {
    let (mut frame, mut client) = window(Backend::Deferred);
    frame.output.allocated = Rect2::from_components(40.0, 41.0, 192.0, 91.0);
    frame.output.chrome = Chrome::Fullscreen;
    client.resizable = false;
    assert_eq!(frame.fit(&Fit { actual: true, ..layout() }, &mut client), None);
    assert_eq!(frame.bounds, frame.display);
    assert_eq!(frame.decoration(), Vector2::ZERO);
    assert_eq!(frame.radius.to_bits(), 0.0_f32.to_bits());
    assert_eq!(client.source, Rect2i::from_components(3, 32, 192, 91));
}

#[test]
fn standalone_capture_retains_a_minimum_title_width_and_preserves_pixel_aspect() {
    let (mut frame, mut client) = window(Backend::Deferred);
    frame.output.chrome = Chrome::Capture;
    frame.style.show_title = false;
    client.received(Vector2i::new(120, 1600), Rect2i::from_components(0, 0, 120, 1600), false);
    frame.fit(&layout(), &mut client);
    assert_eq!(frame.bounds.size, Vector2::new(144.0, 720.0));
    assert_eq!(frame.display.size, Vector2::new(52.0, 692.0));
    assert_eq!(frame.display.position - frame.bounds.position, Vector2::new(46.0, 28.0));
    assert!(frame.title_margin(2.0, 4.0) >= 4.0);
    assert_eq!(
        LandsideWindowInteraction::capture_room(Vector2i::new(40, 10), 5.0),
        Rect2::from_components(5.0, 5.0, 160.0, 120.0)
    );
}

#[test]
fn rounded_corners_resize_without_stealing_pixels_or_clicking_through_a_locked_tile() {
    let (frame, client) = window(Backend::Nested);
    let shown = presented(&frame);
    for side in [Vector2::ONE, -Vector2::ONE, Vector2::new(-1.0, 1.0), Vector2::new(1.0, -1.0)] {
        let point = frame.bounds.center() + side * (frame.bounds.size * 0.5 - Vector2::ONE);
        assert_eq!(frame.edge_at(point, true, false), side);
        let hit = shown.hit(&frame, &client, point, false, false).unwrap();
        assert!(!hit.inside);
        assert_eq!(hit.pixel, Vector2i::new(-1, -1));
        assert_eq!(shown.hit(&frame, &client, point, false, true), None);
    }
    let last = frame.display.end() - Vector2::new(40.0, 0.5);
    assert_eq!(frame.edge_at(last, true, false), Vector2::ZERO);
    assert_eq!(
        shown.hit(&frame, &client, last, false, false).unwrap().pixel.y,
        client.source.end().y - 1
    );
}

#[test]
fn titleless_top_border_is_a_move_handle_only_on_companion_capable_displays() {
    let (mut frame, mut client) = window(Backend::Nested);
    frame.style.show_title = false;
    frame.fit(&layout(), &mut client);
    let border = frame.bounds.position + Vector2::new(54.0, 1.0);
    let content = border + Vector2::new(0.0, 3.0);
    let local = border - frame.bounds.position + Vector2::ONE * frame.style.grip;
    assert!(!frame.on_bar(border, false));
    assert!(frame.on_bar(border, true));
    assert_eq!(frame.cursor(local, None, true, false), CursorShape::VSIZE);
    assert_eq!(frame.cursor(local, None, true, true), CursorShape::MOVE);
    assert_eq!(frame.edge_at(content, true, true), Vector2::ZERO);
    assert!(!frame.on_bar(content, true));
    assert_eq!(frame.cursor(local, Some(Vector2::ONE), true, true), CursorShape::FDIAGSIZE);
    assert_eq!(
        frame.cursor(local, Some(Vector2::new(-1.0, 1.0)), true, true),
        CursorShape::BDIAGSIZE
    );
}

#[test]
fn compact_controls_open_from_the_physical_rim_and_stay_open_over_their_panel() {
    let (mut frame, mut client) = window(Backend::Nested);
    frame.style.show_title = false;
    frame.output.density = Vector2::new(1.75, 1.5);
    frame.fit(&layout(), &mut client);
    let panel = Rect2::from_components(160.0, 91.0, 62.0, 18.0);
    let edge = Vector2::new(174.0, 79.0);
    assert!(frame.show_actions(edge, panel, 4.0, false));
    assert!(!frame.show_actions(panel.center(), panel, 4.0, false));
    assert!(frame.show_actions(panel.center(), panel, 4.0, true));
    assert!(!frame.show_actions(panel.end(), panel, 4.0, true));
    frame.style.show_title = true;
    frame.fit(&layout(), &mut client);
    assert!(!frame.show_actions(edge, panel, 4.0, true));
}

#[test]
fn rendered_client_pixels_round_trip_at_every_density_during_letterboxed_motion() {
    let (mut frame, client) = window(Backend::Nested);
    let shown = Presentation {
        bounds: Rect2::from_components(-105.75, 142.125, 244.5, 210.0),
        display: Rect2::from_components(-92.625, 181.75, 213.125, 146.0),
    };
    for density in [Vector2::ONE, Vector2::new(1.25, 1.5), Vector2::new(2.0, 1.75)] {
        frame.output.density = density;
        for horizontal in (0..320).step_by(9) {
            for vertical in (0..200).step_by(7) {
                let pixel = client.source.position + Vector2i::new(horizontal, vertical);
                let point = shown.point_for(&frame, &client, pixel.to_vector2());
                let hit = shown.hit(&frame, &client, point, false, true).unwrap();
                assert!(hit.inside);
                assert_eq!(hit.pixel, pixel);
            }
        }
    }
}

#[test]
fn captured_wayland_drags_can_escape_the_client_but_standalone_capture_clamps_pixels() {
    let (frame, mut client) = window(Backend::Nested);
    let shown = presented(&frame);
    let point = frame.display.end() + Vector2::new(17.0, 22.0);
    assert!(shown.hit(&frame, &client, point, false, false).is_none());
    let nested = shown.hit(&frame, &client, point, true, false).unwrap();
    assert!(!nested.inside);
    assert_eq!(nested.pixel, client.source.end() + Vector2i::new(17, 22));
    client.backend = Backend::Deferred;
    let captured = shown.hit(&frame, &client, point, true, false).unwrap();
    assert_eq!(captured.pixel, client.source.end() - Vector2i::ONE);
}
