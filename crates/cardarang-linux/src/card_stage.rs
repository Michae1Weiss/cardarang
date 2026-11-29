//! A container that lays out one card in its centre and can move, tilt and
//! squash it without relayout, which is what dragging and flipping need.

use gtk::prelude::*;
use gtk::subclass::prelude::*;
use gtk::{glib, graphene, gsk};

const MARGIN: i32 = 24;
const MAX_CARD_WIDTH: i32 = 620;
const ASPECT: f32 = 0.64;

mod imp {
    use std::cell::{Cell, RefCell};

    use super::*;

    pub struct CardStage {
        pub card: RefCell<Option<gtk::Widget>>,
        pub offset: Cell<(f32, f32)>,
        pub flip_scale: Cell<f32>,
        pub scale: Cell<f32>,
    }

    impl Default for CardStage {
        fn default() -> Self {
            Self {
                card: RefCell::default(),
                offset: Cell::new((0.0, 0.0)),
                flip_scale: Cell::new(1.0),
                scale: Cell::new(1.0),
            }
        }
    }

    #[glib::object_subclass]
    impl ObjectSubclass for CardStage {
        const NAME: &'static str = "CardarangCardStage";
        type Type = super::CardStage;
        type ParentType = gtk::Widget;
    }

    impl ObjectImpl for CardStage {
        fn dispose(&self) {
            if let Some(card) = self.card.take() {
                card.unparent();
            }
        }
    }

    impl WidgetImpl for CardStage {
        fn measure(&self, orientation: gtk::Orientation, _for_size: i32) -> (i32, i32, i32, i32) {
            let Some(card) = self.card.borrow().clone() else { return (0, 0, -1, -1) };
            let (min, _, _, _) = card.measure(orientation, -1);
            let natural = match orientation {
                gtk::Orientation::Horizontal => MAX_CARD_WIDTH,
                _ => (MAX_CARD_WIDTH as f32 * ASPECT) as i32,
            };
            (min + 2 * MARGIN, natural.max(min) + 2 * MARGIN, -1, -1)
        }

        fn size_allocate(&self, width: i32, height: i32, _baseline: i32) {
            let Some(card) = self.card.borrow().clone() else { return };
            let (min_w, _, _, _) = card.measure(gtk::Orientation::Horizontal, -1);
            let card_w = (width - 2 * MARGIN).min(MAX_CARD_WIDTH).max(min_w);
            let (min_h, _, _, _) = card.measure(gtk::Orientation::Vertical, card_w);
            let card_h = ((card_w as f32 * ASPECT) as i32).min(height - 2 * MARGIN).max(min_h);

            let (dx, dy) = self.offset.get();
            let tilt = dx / width.max(1) as f32 * 16.0;
            let scale = self.scale.get();
            // A zero scale would make the transform non-invertible.
            let flip = self.flip_scale.get().max(0.01);
            let transform = gsk::Transform::new()
                .translate(&graphene::Point::new(width as f32 / 2.0 + dx, height as f32 / 2.0 + dy))
                .rotate(tilt)
                .scale(flip * scale, scale)
                .translate(&graphene::Point::new(-card_w as f32 / 2.0, -card_h as f32 / 2.0));
            card.allocate(card_w, card_h, -1, Some(transform));
        }
    }
}

glib::wrapper! {
    pub struct CardStage(ObjectSubclass<imp::CardStage>)
        @extends gtk::Widget,
        @implements gtk::Accessible, gtk::Buildable, gtk::ConstraintTarget;
}

impl CardStage {
    pub fn new(card: &impl IsA<gtk::Widget>) -> Self {
        let stage: Self = glib::Object::new();
        card.set_parent(&stage);
        stage.imp().card.replace(Some(card.clone().upcast()));
        stage
    }

    pub fn offset(&self) -> (f32, f32) {
        self.imp().offset.get()
    }

    pub fn set_offset(&self, x: f32, y: f32) {
        self.imp().offset.set((x, y));
        self.queue_allocate();
    }

    /// Horizontal squash used for the flip: 1 is face-on, 0 is edge-on.
    pub fn set_flip_scale(&self, scale: f32) {
        self.imp().flip_scale.set(scale);
        self.queue_allocate();
    }

    pub fn set_scale(&self, scale: f32) {
        self.imp().scale.set(scale);
        self.queue_allocate();
    }
}
