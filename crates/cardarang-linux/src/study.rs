//! The study screen: one card, flip to see the answer, throw it right if you
//! knew it and left if you didn't.

use std::cell::{Cell, RefCell};
use std::f32::consts::PI;
use std::rc::Rc;

use adw::prelude::*;
use cardarang_core::{Answer, Card, DeckId};
use gtk::{gdk, glib};

use crate::app::{App, now, plural};
use crate::card_stage::CardStage;

/// Fraction of the stage width a card must travel to count as an answer.
const THROW_FRACTION: f32 = 0.18;
/// Below this distance a press-and-release is a tap, which flips the card.
const TAP_SLOP: f64 = 6.0;

pub struct Study {
    ctx: Rc<App>,
    scope: Option<DeckId>,
    content: gtk::Stack,
    title: adw::WindowTitle,
    stage: CardStage,
    faces: gtk::Stack,
    front: gtk::Label,
    question: gtk::Label,
    back: gtk::Label,
    tint_knew: gtk::Box,
    tint_forgot: gtk::Box,
    undo: gtk::Button,
    card: RefCell<Option<Card>>,
    revealed: Cell<bool>,
    busy: Cell<bool>,
    answered: Cell<u32>,
}

pub fn open(ctx: &Rc<App>, scope: Option<DeckId>) {
    let study = build(ctx, scope);
    DEBUG_HANDLE.with(|h| h.replace(Some(Rc::downgrade(&study))));
    let page =adw::NavigationPage::builder().title("Study").child(&study.page_child()).build();

    page.connect_showing(glib::clone!(
        #[strong]
        study,
        move |_| {
            let weak = Rc::downgrade(&study);
            study.ctx.keys.replace(Some(Rc::new(move |key, state| {
                weak.upgrade().is_some_and(|s| s.on_key(key, state))
            })));
            study.ctx.refresh.replace(None);
        }
    ));
    // These handlers hold the only strong references to the session, so it
    // lives exactly as long as the page.
    page.connect_hiding(glib::clone!(
        #[strong]
        study,
        move |_| {
            study.ctx.keys.replace(None);
        }
    ));

    study.load_next();
    ctx.nav.push(&page);
}

pub fn visible(ctx: &App) -> Option<Rc<Study>> {
    ctx.keys.borrow().as_ref()?;
    DEBUG_HANDLE.with(|h| h.borrow().as_ref().and_then(|w| w.upgrade()))
}

thread_local! {
    /// Only for the debug screenshot hooks, which need to poke the session.
    pub static DEBUG_HANDLE: RefCell<Option<std::rc::Weak<Study>>> = const { RefCell::new(None) };
}

fn build(ctx: &Rc<App>, scope: Option<DeckId>) -> Rc<Study> {
    let label = |classes: &[&str]| {
        let l = gtk::Label::builder()
            .wrap(true)
            .wrap_mode(gtk::pango::WrapMode::WordChar)
            .justify(gtk::Justification::Center)
            .max_width_chars(28)
            .selectable(false)
            .build();
        for c in classes {
            l.add_css_class(c);
        }
        l
    };

    let front = label(&["card-text"]);
    let front_face = gtk::Box::builder()
        .orientation(gtk::Orientation::Vertical)
        .valign(gtk::Align::Center)
        .css_classes(["face"])
        .build();
    front_face.append(&front);

    let question = label(&["card-question"]);
    let back = label(&["card-text"]);
    let back_face = gtk::Box::builder()
        .orientation(gtk::Orientation::Vertical)
        .spacing(18)
        .valign(gtk::Align::Center)
        .css_classes(["face"])
        .build();
    back_face.append(&question);
    back_face.append(&back);

    let faces = gtk::Stack::builder().vhomogeneous(false).build();
    faces.add_named(&front_face, Some("front"));
    faces.add_named(&back_face, Some("back"));

    let tint = |kind: &str, text: &str, align: gtk::Align| {
        let stamp = gtk::Label::builder()
            .label(text)
            .css_classes(["stamp"])
            .halign(align)
            .valign(gtk::Align::Start)
            .hexpand(true)
            .build();
        let b = gtk::Box::builder().css_classes(["tint", kind]).can_target(false).opacity(0.0).build();
        b.append(&stamp);
        b
    };
    let tint_knew = tint("knew", "KNEW", gtk::Align::Start);
    let tint_forgot = tint("forgot", "AGAIN", gtk::Align::End);

    let card = gtk::Overlay::builder().css_classes(["flashcard"]).overflow(gtk::Overflow::Hidden).build();
    card.set_child(Some(&faces));
    card.add_overlay(&tint_knew);
    card.add_overlay(&tint_forgot);

    let stage = CardStage::new(&card);
    stage.set_vexpand(true);
    stage.set_cursor_from_name(Some("grab"));

    let title = adw::WindowTitle::new("Study", "");
    let undo = gtk::Button::builder()
        .icon_name("edit-undo-symbolic")
        .tooltip_text("Undo (Ctrl+Z)")
        .sensitive(false)
        .focus_on_click(false)
        .build();

    let study = Rc::new(Study {
        ctx: ctx.clone(),
        scope,
        content: gtk::Stack::builder().transition_type(gtk::StackTransitionType::Crossfade).build(),
        title,
        stage,
        faces,
        front,
        question,
        back,
        tint_knew,
        tint_forgot,
        undo,
        card: RefCell::new(None),
        revealed: Cell::new(false),
        busy: Cell::new(false),
        answered: Cell::new(0),
    });
    study.connect_input();
    study
}

impl Study {
    fn page_child(self: &Rc<Self>) -> gtk::Widget {
        let header = adw::HeaderBar::new();
        header.set_title_widget(Some(&self.title));
        header.pack_end(&self.undo);

        let answer_button = |kind: &str, icon: &str, tooltip: &str| {
            gtk::Button::builder()
                .icon_name(icon)
                .tooltip_text(tooltip)
                .css_classes(["answer-button", "circular", kind])
                .focus_on_click(false)
                .can_focus(false)
                .build()
        };
        let forgot = answer_button("forgot", "window-close-symbolic", "Didn't know (←)");
        let knew = answer_button("knew", "object-select-symbolic", "Knew it (→)");
        forgot.connect_clicked(glib::clone!(
            #[weak(rename_to = s)]
            self,
            move |_| s.throw(Answer::Forgot)
        ));
        knew.connect_clicked(glib::clone!(
            #[weak(rename_to = s)]
            self,
            move |_| s.throw(Answer::Knew)
        ));

        let hint = gtk::Label::builder()
            .label("Space or click to flip  ·  ← didn't know  ·  → knew")
            .css_classes(["hint", "dim-label"])
            .build();
        let buttons = gtk::Box::builder()
            .spacing(48)
            .halign(gtk::Align::Center)
            .margin_bottom(32)
            .build();
        buttons.append(&forgot);
        buttons.append(&knew);

        let session = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(16).build();
        session.append(&self.stage);
        session.append(&hint);
        session.append(&buttons);

        let back = gtk::Button::builder()
            .label("Back")
            .halign(gtk::Align::Center)
            .css_classes(["pill", "suggested-action"])
            .build();
        back.connect_clicked(glib::clone!(
            #[weak(rename_to = s)]
            self,
            move |_| {
                s.ctx.nav.pop();
            }
        ));
        let done = adw::StatusPage::builder()
            .icon_name("emblem-ok-symbolic")
            .title("All done")
            .child(&back)
            .build();

        self.content.add_named(&session, Some("session"));
        self.content.add_named(&done, Some("done"));

        let view = adw::ToolbarView::new();
        view.add_top_bar(&header);
        view.set_content(Some(&self.content));
        view.upcast()
    }

    fn connect_input(self: &Rc<Self>) {
        self.undo.connect_clicked(glib::clone!(
            #[weak(rename_to = s)]
            self,
            move |_| s.undo()
        ));

        let drag = gtk::GestureDrag::new();
        drag.connect_drag_begin(glib::clone!(
            #[weak(rename_to = s)]
            self,
            move |gesture, _, _| {
                if s.busy.get() || s.card.borrow().is_none() {
                    gesture.set_state(gtk::EventSequenceState::Denied);
                } else {
                    s.stage.set_cursor_from_name(Some("grabbing"));
                }
            }
        ));
        drag.connect_drag_update(glib::clone!(
            #[weak(rename_to = s)]
            self,
            move |_, dx, dy| s.drag_to(dx as f32, dy as f32 * 0.35)
        ));
        drag.connect_drag_end(glib::clone!(
            #[weak(rename_to = s)]
            self,
            move |_, dx, dy| {
                s.stage.set_cursor_from_name(Some("grab"));
                if dx.abs() < TAP_SLOP && dy.abs() < TAP_SLOP {
                    s.drag_to(0.0, 0.0);
                    s.flip();
                } else if dx.abs() as f32 > s.throw_distance() {
                    s.throw(if dx > 0.0 { Answer::Knew } else { Answer::Forgot });
                } else {
                    s.snap_back();
                }
            }
        ));
        self.stage.add_controller(drag);
    }

    fn on_key(self: &Rc<Self>, key: gdk::Key, state: gdk::ModifierType) -> bool {
        let ctrl = state.contains(gdk::ModifierType::CONTROL_MASK);
        match key {
            gdk::Key::z | gdk::Key::Z if ctrl => self.undo(),
            _ if ctrl => return false,
            gdk::Key::space | gdk::Key::Return | gdk::Key::Up | gdk::Key::Down => self.flip(),
            gdk::Key::Left | gdk::Key::h => self.throw(Answer::Forgot),
            gdk::Key::Right | gdk::Key::l => self.throw(Answer::Knew),
            gdk::Key::Escape => {
                self.ctx.nav.pop();
            }
            _ => return false,
        }
        true
    }

    fn throw_distance(&self) -> f32 {
        (self.stage.width() as f32 * THROW_FRACTION).max(90.0)
    }

    fn drag_to(&self, x: f32, y: f32) {
        self.stage.set_offset(x, y);
        let progress = (x / self.throw_distance()).clamp(-1.0, 1.0) as f64;
        self.tint_knew.set_opacity(progress.max(0.0));
        self.tint_forgot.set_opacity((-progress).max(0.0));
    }

    fn snap_back(self: &Rc<Self>) {
        let (x, y) = self.stage.offset();
        let target = adw::CallbackAnimationTarget::new(glib::clone!(
            #[weak(rename_to = s)]
            self,
            move |t| s.drag_to(x * t as f32, y * t as f32)
        ));
        let spring = adw::SpringAnimation::new(
            &self.stage,
            1.0,
            0.0,
            adw::SpringParams::new(0.75, 1.0, 400.0),
            target,
        );
        spring.play();
    }

    /// Flies the card off-screen, records the answer and brings in the next.
    fn throw(self: &Rc<Self>, answer: Answer) {
        if self.busy.get() || self.card.borrow().is_none() {
            return;
        }
        self.busy.set(true);
        let (x, y) = self.stage.offset();
        let sign = if answer == Answer::Knew { 1.0 } else { -1.0 };
        let end = sign * self.stage.width() as f32;
        let target = adw::CallbackAnimationTarget::new(glib::clone!(
            #[weak(rename_to = s)]
            self,
            move |t| {
                let t = t as f32;
                s.drag_to(x + (end - x) * t, y * (1.0 - t));
            }
        ));
        let animation = adw::TimedAnimation::new(&self.stage, 0.0, 1.0, 220, target);
        animation.set_easing(adw::Easing::EaseInCubic);
        animation.connect_done(glib::clone!(
            #[weak(rename_to = s)]
            self,
            move |_| {
                s.record(answer);
                s.busy.set(false);
                s.load_next();
            }
        ));
        animation.play();
    }

    fn record(&self, answer: Answer) {
        let Some(card) = self.card.borrow().clone() else { return };
        if let Err(err) = self.ctx.col.borrow_mut().answer(&card.id, answer, now()) {
            self.ctx.report(err);
            return;
        }
        self.answered.set(self.answered.get() + 1);
        self.undo.set_sensitive(true);
    }

    fn flip(self: &Rc<Self>) {
        if self.busy.get() || self.card.borrow().is_none() {
            return;
        }
        self.busy.set(true);
        let to_back = !self.revealed.get();
        let swapped = Cell::new(false);
        let target = adw::CallbackAnimationTarget::new(glib::clone!(
            #[weak(rename_to = s)]
            self,
            move |t| {
                let t = t as f32;
                if t >= 0.5 && !swapped.replace(true) {
                    s.show_face(to_back);
                }
                s.stage.set_flip_scale((PI * t).cos().abs());
            }
        ));
        let animation = adw::TimedAnimation::new(&self.stage, 0.0, 1.0, 280, target);
        animation.set_easing(adw::Easing::EaseInOutCubic);
        animation.connect_done(glib::clone!(
            #[weak(rename_to = s)]
            self,
            move |_| s.busy.set(false)
        ));
        animation.play();
    }

    fn show_face(&self, back: bool) {
        self.revealed.set(back);
        self.faces.set_visible_child_name(if back { "back" } else { "front" });
    }

    fn undo(self: &Rc<Self>) {
        if self.busy.get() || self.answered.get() == 0 {
            return;
        }
        let undone = self.ctx.col.borrow_mut().undo_last_review(now());
        match undone {
            Ok(Some(id)) => {
                self.answered.set(self.answered.get() - 1);
                self.undo.set_sensitive(self.answered.get() > 0);
                match self.ctx.col.borrow().card(&id) {
                    Ok(card) => self.show(card),
                    Err(err) => self.ctx.report(err),
                }
            }
            Ok(None) => self.undo.set_sensitive(false),
            Err(err) => self.ctx.report(err),
        }
    }

    pub fn load_next(self: &Rc<Self>) {
        let next = self.ctx.col.borrow().next_card(self.scope.as_ref(), now());
        match next {
            Ok(Some(card)) => self.show(card),
            Ok(None) => {
                self.card.replace(None);
                self.title.set_subtitle("");
                self.content.set_visible_child_name("done");
            }
            Err(err) => self.ctx.report(err),
        }
    }

    fn show(self: &Rc<Self>, card: Card) {
        self.front.set_label(&card.front.text);
        self.question.set_label(&card.front.text);
        self.back.set_label(&card.back.text);
        self.card.replace(Some(card));
        self.show_face(false);
        self.drag_to(0.0, 0.0);
        self.stage.set_flip_scale(1.0);
        self.content.set_visible_child_name("session");
        self.update_title();
        self.enter();
    }

    fn update_title(&self) {
        let left = self.ctx.col.borrow().study_counts(self.scope.as_ref(), now());
        let subtitle = left.map(|c| format!("{} left", plural(c.total(), "card"))).unwrap_or_default();
        let deck = self.scope.as_ref().and_then(|id| {
            self.ctx.deck_paths().into_iter().find(|(d, _)| d == id).map(|(_, path)| path)
        });
        self.title.set_title(deck.as_deref().unwrap_or("All decks"));
        self.title.set_subtitle(&subtitle);
    }

    /// The next card rises in from slightly smaller, so every answer feels
    /// like a new card rather than the same one changing its text.
    fn enter(self: &Rc<Self>) {
        let target = adw::CallbackAnimationTarget::new(glib::clone!(
            #[weak(rename_to = s)]
            self,
            move |t| {
                s.stage.set_scale(0.94 + 0.06 * t as f32);
                s.stage.set_opacity(t);
            }
        ));
        let animation = adw::TimedAnimation::new(&self.stage, 0.0, 1.0, 180, target);
        animation.set_easing(adw::Easing::EaseOutCubic);
        animation.play();
    }

    pub fn debug_reveal(self: &Rc<Self>) {
        self.show_face(true);
    }

    pub fn debug_drag(&self, x: f32) {
        self.drag_to(x, 0.0);
    }
}
