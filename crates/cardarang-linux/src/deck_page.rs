use std::rc::Rc;

use adw::prelude::*;
use cardarang_core::Deck;
use gtk::{gio, glib};

use crate::app::{App, now, plural};
use crate::widgets::{deck_row, flat_button, list, page_body, section, study_button};
use crate::{add_cards, dialogs};

pub fn open(ctx: &Rc<App>, deck: Deck) {
    let title = adw::WindowTitle::new(&deck.name, "");
    let header = adw::HeaderBar::new();
    header.set_title_widget(Some(&title));

    let menu = gio::Menu::new();
    menu.append(Some("New sub-deck"), Some("deck.new-subdeck"));
    menu.append(Some("Rename"), Some("deck.rename"));
    menu.append(Some("Delete"), Some("deck.delete"));
    header.pack_end(
        &gtk::MenuButton::builder().icon_name("view-more-symbolic").menu_model(&menu).build(),
    );

    let view = adw::ToolbarView::new();
    view.add_top_bar(&header);
    let page = adw::NavigationPage::builder().title(&deck.name).child(&view).build();

    let actions = gio::SimpleActionGroup::new();
    let action = |name: &str, f: fn(&Rc<App>, &Deck)| {
        let a = gio::SimpleAction::new(name, None);
        let deck = deck.clone();
        a.connect_activate(glib::clone!(
            #[weak]
            ctx,
            move |_, _| f(&ctx, &deck)
        ));
        actions.add_action(&a);
    };
    action("new-subdeck", |ctx, deck| dialogs::new_deck(ctx, Some(deck.id.clone())));
    action("rename", dialogs::rename_deck);
    action("delete", dialogs::delete_deck);
    page.insert_action_group("deck", Some(&actions));

    page.connect_showing(glib::clone!(
        #[weak]
        ctx,
        #[weak]
        view,
        #[weak]
        title,
        #[weak]
        page,
        move |_| {
            let deck = deck.clone();
            let render = glib::clone!(
                #[weak]
                ctx,
                #[weak]
                view,
                #[weak]
                title,
                #[weak]
                page,
                move || render(&ctx, &deck, &view, &title, &page)
            );
            render();
            ctx.refresh.replace(Some(Rc::new(render)));
        }
    ));
    ctx.nav.push(&page);
}

fn render(
    ctx: &Rc<App>,
    deck: &Deck,
    view: &adw::ToolbarView,
    title: &adw::WindowTitle,
    page: &adw::NavigationPage,
) {
    let col = ctx.col.borrow();
    // The deck may have been renamed or deleted (also by a sync).
    let Some(current) = col.decks().unwrap_or_default().into_iter().find(|d| d.id == deck.id) else {
        drop(col);
        ctx.nav.pop();
        return;
    };
    let counts = col.study_counts(Some(&deck.id), now()).unwrap_or_default();
    let cards = col.cards_in_deck(&deck.id).unwrap_or_default();
    let total = col.card_count(Some(&deck.id)).unwrap_or(0);
    let subdecks: Vec<Deck> =
        col.decks().unwrap_or_default().into_iter().filter(|d| d.parent.as_ref() == Some(&deck.id)).collect();
    drop(col);

    title.set_title(&current.name);
    page.set_title(&current.name);
    title.set_subtitle(&plural(total, "card"));

    let (scroll, body) = page_body();
    let study = study_button(ctx, Some(deck.id.clone()), counts.total());
    body.append(&study);

    if !subdecks.is_empty() {
        let group = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(12).build();
        group.append(&section("Decks", None));
        let rows = list();
        for sub in &subdecks {
            rows.append(&deck_row(ctx, sub));
        }
        group.append(&rows);
        body.append(&group);
    }

    let add = flat_button("Add cards", "list-add-symbolic");
    let deck_id = deck.id.clone();
    add.connect_clicked(glib::clone!(
        #[weak]
        ctx,
        move |_| add_cards::open(&ctx, Some(deck_id.clone()))
    ));
    let group = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(12).build();
    group.append(&section("Cards", Some(&add)));
    if cards.is_empty() && subdecks.is_empty() {
        group.append(
            &gtk::Label::builder()
                .label("No cards yet. Press Ctrl+N to add some.")
                .css_classes(["dim-label"])
                .margin_top(12)
                .build(),
        );
    } else if !cards.is_empty() {
        let rows = list();
        for card in cards {
            let row = adw::ActionRow::builder()
                .title(&card.front.text)
                .subtitle(&card.back.text)
                .use_markup(false)
                .activatable(true)
                .build();
            row.connect_activated(glib::clone!(
                #[weak]
                ctx,
                move |_| dialogs::edit_card(&ctx, &card)
            ));
            rows.append(&row);
        }
        group.append(&rows);
    }
    body.append(&group);

    view.set_content(Some(&scroll));
    if study.is_sensitive() {
        study.grab_focus();
    }
}
