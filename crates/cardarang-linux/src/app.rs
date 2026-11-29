use std::cell::RefCell;
use std::fmt::Display;
use std::rc::Rc;

use cardarang_core::{Collection, Deck, DeckId, Now};
use gtk::{gdk, glib};

pub type KeyHandler = Rc<dyn Fn(gdk::Key, gdk::ModifierType) -> bool>;

/// Application-wide state shared by all pages.
pub struct App {
    pub col: RefCell<Collection>,
    pub window: adw::ApplicationWindow,
    pub nav: adw::NavigationView,
    pub toasts: adw::ToastOverlay,
    /// Re-renders whichever page is visible; pages install it when shown.
    pub refresh: RefCell<Option<Rc<dyn Fn()>>>,
    /// Keyboard handling of the visible page, run before any focused widget
    /// sees the key so that Space and the arrows always reach the card.
    pub keys: RefCell<Option<KeyHandler>>,
    /// Preselected in the add-cards dialog when no deck is open.
    pub last_deck: RefCell<Option<DeckId>>,
}

impl App {
    pub fn report(&self, err: impl Display) {
        self.toasts.add_toast(adw::Toast::new(&err.to_string()));
    }

    pub fn refresh(&self) {
        let refresh = self.refresh.borrow().clone();
        if let Some(refresh) = refresh {
            refresh();
        }
    }

    /// Every deck labelled with its full path, e.g. "Languages / Japanese".
    pub fn deck_paths(&self) -> Vec<(DeckId, String)> {
        let decks = self.col.borrow().decks().unwrap_or_default();
        let path = |deck: &Deck| {
            let mut parts = vec![deck.name.clone()];
            let mut parent = deck.parent.clone();
            while let Some(p) = parent {
                match decks.iter().find(|d| d.id == p) {
                    Some(d) => {
                        parts.push(d.name.clone());
                        parent = d.parent.clone();
                    }
                    None => break,
                }
            }
            parts.reverse();
            parts.join(" / ")
        };
        let mut paths: Vec<_> = decks.iter().map(|d| (d.id.clone(), path(d))).collect();
        paths.sort_by_key(|(_, path)| path.to_lowercase());
        paths
    }
}

pub fn now() -> Now {
    let dt = glib::DateTime::now_local().expect("local time is available");
    let ms = dt.to_unix() * 1000 + i64::from(dt.microsecond()) / 1000;
    Now::new(ms, (dt.utc_offset().as_seconds()) as i32)
}

pub fn plural(n: u32, word: &str) -> String {
    if n == 1 { format!("{n} {word}") } else { format!("{n} {word}s") }
}
