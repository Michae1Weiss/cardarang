//! Development hooks driven by environment variables, used to capture
//! screenshots of specific states without clicking through the app:
//!
//! - `CARDARANG_SCREENSHOT=out.png` renders the window and quits
//! - `CARDARANG_OPEN=study` starts a study session over all decks
//! - `CARDARANG_OPEN=deck:<name>` opens that deck
//! - `CARDARANG_OPEN=add` opens the add-cards dialog
//! - `CARDARANG_REVEAL=1` shows the answer side
//! - `CARDARANG_DRAG=<px>` holds the card dragged by that many pixels

use std::rc::Rc;
use std::time::Duration;

use adw::prelude::*;
use gtk::glib;

use crate::app::App;
use crate::{add_cards, deck_page, study};

pub fn apply(ctx: &Rc<App>) {
    let var = |name: &str| std::env::var(name).ok();
    match var("CARDARANG_OPEN").as_deref() {
        Some("study") => study::open(ctx, None),
        Some("add") => add_cards::open(ctx, None),
        Some(open) if open.starts_with("deck:") => {
            let name = &open["deck:".len()..];
            let deck = ctx.col.borrow().decks().unwrap_or_default().into_iter().find(|d| d.name == name);
            if let Some(deck) = deck {
                deck_page::open(ctx, deck);
            }
        }
        _ => {}
    }
    let Some(path) = var("CARDARANG_SCREENSHOT") else { return };
    let reveal = var("CARDARANG_REVEAL").is_some();
    let drag: Option<f32> = var("CARDARANG_DRAG").and_then(|d| d.parse().ok());

    // Let page transitions and entrance animations finish first.
    glib::timeout_add_local_once(
        Duration::from_millis(900),
        glib::clone!(
            #[weak]
            ctx,
            move || {
                if let Some(study) = study::visible(&ctx) {
                    if reveal {
                        study.debug_reveal();
                    }
                    if let Some(x) = drag {
                        study.debug_drag(x);
                    }
                }
                glib::timeout_add_local_once(
                    Duration::from_millis(150),
                    glib::clone!(
                        #[weak]
                        ctx,
                        move || {
                            screenshot(&ctx.window, &path);
                            ctx.window.application().expect("app").quit();
                        }
                    ),
                );
            }
        ),
    );
}

fn screenshot(window: &adw::ApplicationWindow, path: &str) {
    let paintable = gtk::WidgetPaintable::new(Some(window));
    let (w, h) = (window.width() as f64, window.height() as f64);
    let snapshot = gtk::Snapshot::new();
    paintable.snapshot(&snapshot, w, h);
    let Some(node) = snapshot.to_node() else { return };
    let renderer = window.renderer().expect("realized window has a renderer");
    let texture = renderer.render_texture(&node, None);
    if let Err(err) = texture.save_to_png(path) {
        eprintln!("screenshot failed: {err}");
    }
}
