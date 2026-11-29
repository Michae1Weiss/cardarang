//! Fast card entry: type the front, Enter, type the back, Enter. The card is
//! saved and the dialog is ready for the next one.

use std::cell::Cell;
use std::rc::Rc;

use adw::prelude::*;
use cardarang_core::{DeckId, Side};
use gtk::glib;

use crate::app::{App, now, plural};
use crate::dialogs;

pub fn open(ctx: &Rc<App>, deck: Option<DeckId>) {
    let decks = ctx.deck_paths();
    if decks.is_empty() {
        dialogs::new_deck(ctx, None);
        return;
    }

    let names: Vec<&str> = decks.iter().map(|(_, path)| path.as_str()).collect();
    let picker = gtk::DropDown::from_strings(&names);
    let deck = deck.or_else(|| ctx.last_deck.borrow().clone());
    let preselected = deck.and_then(|id| decks.iter().position(|(d, _)| *d == id));
    picker.set_selected(preselected.unwrap_or(0) as u32);
    let deck_row = adw::ActionRow::builder().title("Deck").build();
    picker.set_valign(gtk::Align::Center);
    deck_row.add_suffix(&picker);

    let front = adw::EntryRow::builder().title("Front").build();
    let back = adw::EntryRow::builder().title("Back").build();
    let fields = gtk::ListBox::builder()
        .selection_mode(gtk::SelectionMode::None)
        .css_classes(["boxed-list"])
        .build();
    fields.append(&deck_row);
    fields.append(&front);
    fields.append(&back);

    let status = gtk::Label::builder()
        .label("Enter moves to the back, Enter again saves")
        .css_classes(["dim-label", "caption"])
        .build();

    let body = gtk::Box::builder()
        .orientation(gtk::Orientation::Vertical)
        .spacing(16)
        .margin_top(12)
        .margin_bottom(24)
        .margin_start(24)
        .margin_end(24)
        .build();
    body.append(&fields);
    body.append(&status);

    let view = adw::ToolbarView::new();
    view.add_top_bar(&adw::HeaderBar::new());
    view.set_content(Some(&body));
    let dialog = adw::Dialog::builder().title("Add cards").content_width(520).child(&view).build();

    let added = Rc::new(Cell::new(0u32));
    front.connect_entry_activated(glib::clone!(
        #[weak]
        back,
        move |_| {
            back.grab_focus();
        }
    ));
    back.connect_entry_activated(glib::clone!(
        #[weak]
        ctx,
        #[weak]
        front,
        #[weak]
        status,
        #[weak]
        picker,
        move |back| {
            let (deck, _) = &decks[picker.selected() as usize];
            let result = ctx.col.borrow().add_card(deck, &Side::text(front.text()), &Side::text(back.text()), now());
            match result {
                Ok(_) => {
                    ctx.last_deck.replace(Some(deck.clone()));
                    added.set(added.get() + 1);
                    status.set_label(&format!("Added {}", plural(added.get(), "card")));
                    front.set_text("");
                    back.set_text("");
                    front.grab_focus();
                    ctx.refresh();
                }
                Err(err) => status.set_label(&err.to_string()),
            }
        }
    ));

    dialog.present(Some(&ctx.window));
    front.grab_focus();
}
