use std::rc::Rc;

use adw::prelude::*;
use cardarang_core::{Card, Deck, DeckId, Side};
use gtk::glib;

use crate::app::{App, now};

/// A one-field dialog whose confirm button is enabled only for non-empty
/// input and which confirms on Enter.
fn text_prompt(
    ctx: &Rc<App>,
    heading: &str,
    initial: &str,
    confirm: &str,
    on_confirm: impl Fn(&Rc<App>, &str) + 'static,
) {
    let entry = gtk::Entry::builder().text(initial).activates_default(true).build();
    let dialog = adw::AlertDialog::new(Some(heading), None);
    dialog.add_responses(&[("cancel", "Cancel"), ("ok", confirm)]);
    dialog.set_response_appearance("ok", adw::ResponseAppearance::Suggested);
    dialog.set_default_response(Some("ok"));
    dialog.set_close_response("cancel");
    dialog.set_response_enabled("ok", !initial.trim().is_empty());
    dialog.set_extra_child(Some(&entry));
    entry.connect_changed(glib::clone!(
        #[weak]
        dialog,
        move |e| dialog.set_response_enabled("ok", !e.text().trim().is_empty())
    ));
    dialog.connect_response(
        Some("ok"),
        glib::clone!(
            #[weak]
            ctx,
            #[weak]
            entry,
            move |_, _| on_confirm(&ctx, &entry.text())
        ),
    );
    dialog.present(Some(&ctx.window));
    entry.grab_focus();
}

pub fn new_deck(ctx: &Rc<App>, parent: Option<DeckId>) {
    let heading = if parent.is_some() { "New sub-deck" } else { "New deck" };
    text_prompt(ctx, heading, "", "Create", move |ctx, name| {
        let result = ctx.col.borrow().create_deck(name, parent.as_ref(), now());
        match result {
            Ok(_) => ctx.refresh(),
            Err(err) => ctx.report(err),
        }
    });
}

pub fn rename_deck(ctx: &Rc<App>, deck: &Deck) {
    let id = deck.id.clone();
    text_prompt(ctx, "Rename deck", &deck.name, "Rename", move |ctx, name| {
        let result = ctx.col.borrow().rename_deck(&id, name, now());
        match result {
            Ok(()) => ctx.refresh(),
            Err(err) => ctx.report(err),
        }
    });
}

pub fn delete_deck(ctx: &Rc<App>, deck: &Deck) {
    let total = ctx.col.borrow().card_count(Some(&deck.id)).unwrap_or(0);
    let dialog = adw::AlertDialog::new(
        Some(&format!("Delete “{}”?", deck.name)),
        Some(&format!(
            "This deletes the deck, its sub-decks and {}. This cannot be undone.",
            crate::app::plural(total, "card")
        )),
    );
    dialog.add_responses(&[("cancel", "Cancel"), ("delete", "Delete")]);
    dialog.set_response_appearance("delete", adw::ResponseAppearance::Destructive);
    dialog.set_close_response("cancel");
    let id = deck.id.clone();
    dialog.connect_response(
        Some("delete"),
        glib::clone!(
            #[weak]
            ctx,
            move |_, _| {
                let result = ctx.col.borrow_mut().delete_deck(&id, now());
                match result {
                    Ok(()) => {
                        ctx.nav.pop();
                    }
                    Err(err) => ctx.report(err),
                }
            }
        ),
    );
    dialog.present(Some(&ctx.window));
}

pub fn edit_card(ctx: &Rc<App>, card: &Card) {
    let front = gtk::Entry::builder().text(&card.front.text).placeholder_text("Front").build();
    let back = gtk::Entry::builder().text(&card.back.text).placeholder_text("Back").activates_default(true).build();
    front.connect_activate(glib::clone!(
        #[weak]
        back,
        move |_| {
            back.grab_focus();
        }
    ));
    let fields = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(12).build();
    fields.append(&front);
    fields.append(&back);

    let dialog = adw::AlertDialog::new(Some("Edit card"), None);
    dialog.add_responses(&[("delete", "Delete"), ("cancel", "Cancel"), ("save", "Save")]);
    dialog.set_response_appearance("delete", adw::ResponseAppearance::Destructive);
    dialog.set_response_appearance("save", adw::ResponseAppearance::Suggested);
    dialog.set_default_response(Some("save"));
    dialog.set_close_response("cancel");
    dialog.set_extra_child(Some(&fields));

    let id = card.id.clone();
    let media = (card.front.media.clone(), card.back.media.clone());
    dialog.connect_response(
        None,
        glib::clone!(
            #[weak]
            ctx,
            #[weak]
            front,
            #[weak]
            back,
            move |_, response| {
                let col = ctx.col.borrow();
                let result = match response {
                    "save" => {
                        // The entries edit only the text; the card keeps its media.
                        let front = Side { text: front.text().into(), media: media.0.clone() };
                        let back = Side { text: back.text().into(), media: media.1.clone() };
                        col.update_card(&id, &front, &back, now())
                    }
                    "delete" => col.delete_card(&id, now()),
                    _ => return,
                };
                drop(col);
                match result {
                    Ok(()) => ctx.refresh(),
                    Err(err) => ctx.report(err),
                }
            }
        ),
    );
    dialog.present(Some(&ctx.window));
    front.grab_focus();
}
