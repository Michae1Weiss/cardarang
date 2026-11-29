//! Pieces shared by the home and deck pages.

use std::rc::Rc;

use adw::prelude::*;
use cardarang_core::{Deck, DeckId};
use gtk::glib;

use crate::app::{App, now, plural};
use crate::{deck_page, study};

/// The primary action of a page: the biggest, most colourful thing on it.
pub fn study_button(ctx: &Rc<App>, scope: Option<DeckId>, count: u32) -> gtk::Button {
    let label = if count == 0 {
        "All caught up".to_string()
    } else {
        format!("Study {}", plural(count, "card"))
    };
    let button = gtk::Button::builder()
        .label(label)
        .sensitive(count > 0)
        .css_classes(["pill", "suggested-action", "study-button"])
        .build();
    button.connect_clicked(glib::clone!(
        #[weak]
        ctx,
        move |_| study::open(&ctx, scope.clone())
    ));
    button
}

pub fn page_body() -> (gtk::ScrolledWindow, gtk::Box) {
    let body = gtk::Box::builder()
        .orientation(gtk::Orientation::Vertical)
        .spacing(24)
        .margin_top(32)
        .margin_bottom(32)
        .margin_start(16)
        .margin_end(16)
        .build();
    let clamp = adw::Clamp::builder().maximum_size(560).child(&body).build();
    let scroll = gtk::ScrolledWindow::builder()
        .hscrollbar_policy(gtk::PolicyType::Never)
        .child(&clamp)
        .build();
    (scroll, body)
}

pub fn section(title: &str, action: Option<&gtk::Button>) -> gtk::Box {
    let header = gtk::Box::builder().spacing(12).build();
    header.append(
        &gtk::Label::builder().label(title).css_classes(["heading"]).hexpand(true).xalign(0.0).build(),
    );
    if let Some(action) = action {
        header.append(action);
    }
    header
}

pub fn list() -> gtk::ListBox {
    gtk::ListBox::builder()
        .selection_mode(gtk::SelectionMode::None)
        .css_classes(["boxed-list"])
        .build()
}

pub fn deck_row(ctx: &Rc<App>, deck: &Deck) -> adw::ActionRow {
    let col = ctx.col.borrow();
    let due = col.study_counts(Some(&deck.id), now()).map(|c| c.total()).unwrap_or(0);
    let total = col.card_count(Some(&deck.id)).unwrap_or(0);
    let subtitle = if due > 0 {
        format!("{} to study · {}", due, plural(total, "card"))
    } else {
        plural(total, "card")
    };
    let row = adw::ActionRow::builder()
        .title(&deck.name)
        .subtitle(subtitle)
        .use_markup(false)
        .activatable(true)
        .build();
    row.add_suffix(&gtk::Image::from_icon_name("go-next-symbolic"));
    let deck = deck.clone();
    row.connect_activated(glib::clone!(
        #[weak]
        ctx,
        move |_| deck_page::open(&ctx, deck.clone())
    ));
    row
}

pub fn flat_button(label: &str, icon: &str) -> gtk::Button {
    let content = adw::ButtonContent::builder().label(label).icon_name(icon).build();
    gtk::Button::builder().child(&content).css_classes(["flat"]).build()
}
