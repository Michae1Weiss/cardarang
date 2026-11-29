mod add_cards;
mod app;
mod card_stage;
mod debug;
mod deck_page;
mod dialogs;
mod home;
mod study;
mod widgets;

use std::cell::RefCell;
use std::path::PathBuf;
use std::rc::Rc;

use adw::prelude::*;
use cardarang_core::Collection;
use gtk::{gdk, gio, glib};

use crate::app::App;

const APP_ID: &str = "app.cardarang.Cardarang";

fn main() -> glib::ExitCode {
    let gapp = adw::Application::builder().application_id(APP_ID).build();
    gapp.connect_startup(|_| load_css());
    gapp.connect_activate(build);
    gapp.run()
}

fn load_css() {
    let provider = gtk::CssProvider::new();
    provider.load_from_string(include_str!("style.css"));
    gtk::style_context_add_provider_for_display(
        &gdk::Display::default().expect("a display"),
        &provider,
        gtk::STYLE_PROVIDER_PRIORITY_APPLICATION,
    );
}

/// `CARDARANG_DATA` overrides the collection file, for development.
fn collection_path() -> PathBuf {
    if let Some(path) = std::env::var_os("CARDARANG_DATA") {
        return path.into();
    }
    let dir = glib::user_data_dir().join("cardarang");
    std::fs::create_dir_all(&dir).expect("data directory is writable");
    dir.join("collection.sqlite")
}

fn build(gapp: &adw::Application) {
    if let Some(window) = gapp.active_window() {
        window.present();
        return;
    }
    let col = match Collection::open(&collection_path()) {
        Ok(col) => col,
        Err(err) => {
            eprintln!("cannot open collection: {err}");
            gapp.quit();
            return;
        }
    };

    let nav = adw::NavigationView::new();
    let toasts = adw::ToastOverlay::new();
    toasts.set_child(Some(&nav));
    let window = adw::ApplicationWindow::builder()
        .application(gapp)
        .title("Cardarang")
        .default_width(920)
        .default_height(720)
        .width_request(360)
        .height_request(480)
        .content(&toasts)
        .build();

    let ctx = Rc::new(App {
        col: RefCell::new(col),
        window: window.clone(),
        nav: nav.clone(),
        toasts,
        refresh: RefCell::new(None),
        keys: RefCell::new(None),
        last_deck: RefCell::new(None),
    });

    // Everything else holds the app state weakly; the window owns it.
    window.connect_close_request(glib::clone!(
        #[strong]
        ctx,
        move |_| {
            ctx.keys.replace(None);
            ctx.refresh.replace(None);
            glib::Propagation::Proceed
        }
    ));

    let keys = gtk::EventControllerKey::new();
    keys.set_propagation_phase(gtk::PropagationPhase::Capture);
    keys.connect_key_pressed(glib::clone!(
        #[weak]
        ctx,
        #[upgrade_or]
        glib::Propagation::Proceed,
        move |_, key, _, state| {
            if ctx.window.visible_dialog().is_some() {
                return glib::Propagation::Proceed;
            }
            let handler = ctx.keys.borrow().clone();
            match handler {
                Some(handler) if handler(key, state) => glib::Propagation::Stop,
                _ => glib::Propagation::Proceed,
            }
        }
    ));
    window.add_controller(keys);

    let add_cards = gio::SimpleAction::new("add-cards", None);
    add_cards.connect_activate(glib::clone!(
        #[weak]
        ctx,
        move |_, _| add_cards::open(&ctx, None)
    ));
    window.add_action(&add_cards);
    gapp.set_accels_for_action("win.add-cards", &["<Control>n"]);

    nav.add(&home::page(&ctx));
    window.present();
    debug::apply(&ctx);
}
