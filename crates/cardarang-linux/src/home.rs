use std::rc::Rc;

use adw::prelude::*;
use gtk::glib;

use crate::app::{App, now, plural};
use crate::dialogs;
use crate::widgets::{deck_row, flat_button, list, page_body, section, study_button};

pub fn page(ctx: &Rc<App>) -> adw::NavigationPage {
    let header = adw::HeaderBar::new();
    let add = gtk::Button::builder()
        .icon_name("list-add-symbolic")
        .tooltip_text("Add cards (Ctrl+N)")
        .action_name("win.add-cards")
        .build();
    header.pack_end(&add);

    let view = adw::ToolbarView::new();
    view.add_top_bar(&header);
    let page = adw::NavigationPage::builder().title("Cardarang").tag("home").child(&view).build();

    page.connect_showing(glib::clone!(
        #[weak]
        ctx,
        #[weak]
        view,
        move |_| {
            let render = glib::clone!(
                #[weak]
                ctx,
                #[weak]
                view,
                move || render(&ctx, &view)
            );
            render();
            ctx.refresh.replace(Some(Rc::new(render)));
        }
    ));
    page
}

fn render(ctx: &Rc<App>, view: &adw::ToolbarView) {
    let col = ctx.col.borrow();
    let now = now();
    let decks = col.decks().unwrap_or_default();
    if decks.is_empty() {
        drop(col);
        view.set_content(Some(&empty_state(ctx)));
        return;
    }

    let counts = col.study_counts(None, now).unwrap_or_default();
    let reviewed = col.reviewed_today(now).unwrap_or(0);
    let total = col.card_count(None).unwrap_or(0);
    drop(col);

    let (scroll, body) = page_body();
    let study = study_button(ctx, None, counts.total());
    body.append(&study);
    body.append(
        &gtk::Label::builder()
            .label(format!("{} reviewed today · {} in total", reviewed, plural(total, "card")))
            .css_classes(["stats", "dim-label"])
            .build(),
    );

    let new_deck = flat_button("New deck", "list-add-symbolic");
    new_deck.connect_clicked(glib::clone!(
        #[weak]
        ctx,
        move |_| dialogs::new_deck(&ctx, None)
    ));
    let group = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(12).build();
    group.append(&section("Decks", Some(&new_deck)));
    let rows = list();
    for deck in decks.iter().filter(|d| d.parent.is_none()) {
        rows.append(&deck_row(ctx, deck));
    }
    group.append(&rows);
    body.append(&group);

    view.set_content(Some(&scroll));
    if study.is_sensitive() {
        study.grab_focus();
    }
}

fn empty_state(ctx: &Rc<App>) -> gtk::Widget {
    let create = gtk::Button::builder()
        .label("Create a deck")
        .halign(gtk::Align::Center)
        .css_classes(["pill", "suggested-action"])
        .build();
    create.connect_clicked(glib::clone!(
        #[weak]
        ctx,
        move |_| dialogs::new_deck(&ctx, None)
    ));
    adw::StatusPage::builder()
        .icon_name("view-paged-symbolic")
        .title("No decks yet")
        .description("Create a deck, then add cards to it.")
        .child(&create)
        .build()
        .upcast()
}
