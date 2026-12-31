//! Global, Y-up AppKit points. A gesture keeps its starting document so that
//! hundreds of mouse events result in a single undo step.
use crate::scene::{Point, Rect, between};
use std::{
    cell::RefCell,
    collections::VecDeque,
    ffi::{CStr, CString, c_char},
    rc::Rc,
};

const SELECT: u32 = 0;
const RECT: u32 = 1;
const ARROW: u32 = 2;
const TEXT: u32 = 3;
const FINISH: u32 = 4;
const MOSAIC: u32 = 9;

#[derive(Clone, Copy, Default, PartialEq, Debug)]
#[repr(C)]
struct Mark {
    from: Point,
    to: Point,
    kind: u32,
    color: u32,
    size: f64,
    title: *const c_char,
}

#[derive(Clone, PartialEq)]
struct Annotation {
    mark: Mark,
    // Keep the allocation behind mark.title stable across history snapshots.
    _text: Option<Rc<CString>>,
}
#[derive(Clone, Default, PartialEq)]
struct Document {
    selection: Rect,
    marks: Vec<Annotation>,
}
#[derive(Clone, Copy)]
enum Part {
    Body,
    Corner(i8, i8),
    Tail,
    Tip,
}
#[derive(Clone, Copy)]
enum Drag {
    New,
    Move,
    Resize(i8, i8),
    Ink(Mark),
    Object(usize, Part),
}

struct Gesture {
    drag: Drag,
    start: Point,
    before: Document,
}
#[derive(Default)]
struct Editor {
    doc: Document,
    selected: Option<usize>,
    history: VecDeque<Document>,
    gesture: Option<Gesture>,
    revision: u64,
}

impl Point {
    fn offset(self, x: f64, y: f64) -> Self {
        Self {
            x: self.x + x,
            y: self.y + y,
        }
    }
    fn distance(self, b: Self) -> f64 {
        (self.x - b.x).hypot(self.y - b.y)
    }
    fn snapped(self, origin: Self) -> Self {
        let step = std::f64::consts::FRAC_PI_4;
        let a = (((self.y - origin.y).atan2(self.x - origin.x)) / step).round() * step;
        let len = self.distance(origin);
        origin.offset((len * a.cos()).round(), (len * a.sin()).round())
    }
}
impl Rect {
    fn contains(self, p: Point) -> bool {
        self.w > 0.
            && self.h > 0.
            && p.x >= self.x
            && p.x <= self.right()
            && p.y >= self.y
            && p.y <= self.top()
    }
    fn handle(self, p: Point) -> (i8, i8) {
        fn axis(a: f64, b: f64, x: f64) -> i8 {
            let d1 = (x - a).abs();
            let d2 = (x - b).abs();
            if d1.min(d2) > 5_f64.min((b - a) * 0.25) {
                0
            } else if d1 < d2 {
                -1
            } else {
                1
            }
        }
        if self.w <= 0.
            || self.h <= 0.
            || p.x < self.x - 5.
            || p.x > self.right() + 5.
            || p.y < self.y - 5.
            || p.y > self.top() + 5.
        {
            return (0, 0);
        }
        (
            axis(self.x, self.right(), p.x),
            axis(self.y, self.top(), p.y),
        )
    }
    fn resized(self, x: i8, y: i8, dx: f64, dy: f64) -> Self {
        let mut a = Point {
            x: self.x,
            y: self.y,
        };
        let mut b = Point {
            x: self.right(),
            y: self.top(),
        };
        if x < 0 {
            a.x = (a.x + dx).min(b.x - 1.)
        }
        if y < 0 {
            a.y = (a.y + dy).min(b.y - 1.)
        }
        if x > 0 {
            b.x = (b.x + dx).max(a.x + 1.)
        }
        if y > 0 {
            b.y = (b.y + dy).max(a.y + 1.)
        }
        between(a, b)
    }
}

impl Mark {
    fn shifted(self, dx: f64, dy: f64) -> Self {
        Self {
            from: self.from.offset(dx, dy),
            to: self.to.offset(dx, dy),
            ..self
        }
    }
    fn hit(self, p: Point, text_hit: bool) -> Option<Part> {
        let a = self.from;
        let b = self.to;
        match self.kind {
            RECT => {
                let r = between(a, b);
                let tol = 5. + self.size / 2.;
                if p.x < r.x - tol
                    || p.x > r.right() + tol
                    || p.y < r.y - tol
                    || p.y > r.top() + tol
                {
                    return None;
                }
                let horizontal = if (p.x - r.x).abs() < 7. {
                    -1
                } else if (p.x - r.right()).abs() < 7. {
                    1
                } else {
                    0
                };
                let vertical = if (p.y - r.y).abs() < 7. {
                    -1
                } else if (p.y - r.top()).abs() < 7. {
                    1
                } else {
                    0
                };
                let mid_x = (p.x - r.x - r.w / 2.).abs() < 6.;
                let mid_y = (p.y - r.y - r.h / 2.).abs() < 6.;
                if (horizontal != 0 && (vertical != 0 || mid_y)) || (vertical != 0 && mid_x) {
                    Some(Part::Corner(horizontal, vertical))
                } else {
                    Some(Part::Body)
                }
            }
            MOSAIC => {
                let r = between(a, b);
                let (x, y) = r.handle(p);
                if (x, y) != (0, 0) {
                    Some(Part::Corner(x, y))
                } else {
                    r.contains(p).then_some(Part::Body)
                }
            }
            ARROW => {
                if p.distance(a) <= 7. {
                    return Some(Part::Tail);
                }
                if p.distance(b) <= 7. {
                    return Some(Part::Tip);
                }
                let (x, y) = (b.x - a.x, b.y - a.y);
                let t =
                    (((p.x - a.x) * x + (p.y - a.y) * y) / (x * x + y * y).max(1.)).clamp(0., 1.);
                (p.distance(a.offset(t * x, t * y)) <= 5. + self.size / 2.).then_some(Part::Body)
            }
            TEXT if text_hit => Some(Part::Body),
            _ => None,
        }
    }
}
impl Editor {
    fn changed(&mut self, before: Document) {
        if self.doc == before {
            return;
        }
        if self.history.len() >= 64 {
            self.history.pop_front();
        }
        if !before.marks.is_empty() || !self.doc.marks.is_empty() {
            self.history.push_back(before);
        }
        self.revision += 1;
    }
    fn undo(&mut self) {
        if self.gesture.is_none()
            && let Some(doc) = self.history.pop_back()
        {
            self.doc = doc;
            self.selected = None;
            self.revision += 1;
        }
    }
    // An unfilled rectangle must not swallow clicks on a label or arrow inside it.
    fn hit(&self, p: Point, text_hit: isize) -> Option<(usize, Part)> {
        let mut interior = None;
        for (i, item) in self.doc.marks.iter().enumerate().rev() {
            let mark = item.mark;
            if let Some(part) = mark.hit(p, text_hit == i as isize) {
                if mark.kind == RECT && matches!(part, Part::Body) {
                    let r = between(mark.from, mark.to);
                    let margin = (p.x - r.x)
                        .min(r.right() - p.x)
                        .min(p.y - r.y)
                        .min(r.top() - p.y);
                    if margin > 5. + mark.size / 2. {
                        interior.get_or_insert((i, part));
                        continue;
                    }
                }
                return Some((i, part));
            }
        }
        interior
    }
    fn begin(
        &mut self,
        p: Point,
        tool: u32,
        color: u32,
        size: f64,
        double: bool,
        text_hit: isize,
    ) -> u32 {
        let r = self.doc.selection;
        let inside = r.contains(p);
        let (x, y) = r.handle(p);
        self.selected = None;
        let drag = if inside && tool == TEXT {
            self.selected = usize::try_from(text_hit).ok().filter(|&i| {
                self.doc
                    .marks
                    .get(i)
                    .is_some_and(|item| item.mark.kind == TEXT)
            });
            return TEXT;
        } else if inside && matches!(tool, RECT | ARROW | MOSAIC) {
            Drag::Ink(Mark {
                from: p,
                to: p,
                kind: tool,
                color,
                size,
                title: std::ptr::null(),
            })
        } else if inside && let Some((idx, part)) = self.hit(p, text_hit) {
            self.selected = Some(idx);
            if double && self.doc.marks[idx].mark.kind == TEXT {
                return TEXT;
            }
            Drag::Object(idx, part)
        } else if inside && double && tool == SELECT {
            return FINISH;
        } else if (x, y) != (0, 0) {
            Drag::Resize(x, y)
        } else if inside {
            Drag::Move
        } else {
            Drag::New
        };
        self.gesture = Some(Gesture {
            drag,
            start: p,
            before: self.doc.clone(),
        });
        0
    }
    fn update(&mut self, p: Point, end: bool, snap: bool) {
        let Some(mut g) = self.gesture.take() else {
            return;
        };
        let r = g.before.selection;
        let dx = p.x - g.start.x;
        let dy = p.y - g.start.y;
        match g.drag {
            Drag::New => {
                if dx == 0. && dy == 0. && end {
                    self.doc = g.before;
                    return;
                }
                self.doc.selection = between(g.start, p);
                self.doc.marks.clear();
            }
            Drag::Move => {
                self.doc.selection = Rect {
                    x: r.x + dx,
                    y: r.y + dy,
                    ..r
                };
                for (item, base) in self.doc.marks.iter_mut().zip(&g.before.marks) {
                    item.mark = base.mark.shifted(dx, dy);
                }
            }
            Drag::Resize(x, y) => self.doc.selection = r.resized(x, y, dx, dy),
            Drag::Ink(mut m) => {
                m.to = if snap && m.kind == ARROW {
                    p.snapped(m.from)
                } else {
                    p
                };
                g.drag = Drag::Ink(m);
                if end
                    && m.from.distance(m.to) > 1.
                    && (m.kind == ARROW || (m.from.x != m.to.x && m.from.y != m.to.y))
                {
                    self.selected = Some(self.doc.marks.len());
                    self.doc.marks.push(Annotation {
                        mark: m,
                        _text: None,
                    });
                }
            }
            Drag::Object(i, part) => {
                let mut m = g.before.marks[i].mark;
                match part {
                    Part::Body => m = m.shifted(dx, dy),
                    Part::Tail => {
                        m.from = m.from.offset(dx, dy);
                        if snap {
                            m.from = m.from.snapped(m.to)
                        }
                    }
                    Part::Tip => {
                        m.to = m.to.offset(dx, dy);
                        if snap {
                            m.to = m.to.snapped(m.from)
                        }
                    }
                    Part::Corner(x, y) => {
                        let b = between(m.from, m.to).resized(x, y, dx, dy);
                        m.from = Point { x: b.x, y: b.y };
                        m.to = Point {
                            x: b.right(),
                            y: b.top(),
                        };
                    }
                }
                if m.kind != ARROW || m.from.distance(m.to) > 1. {
                    self.doc.marks[i].mark = m;
                }
            }
        }
        if end {
            self.changed(g.before)
        } else {
            self.gesture = Some(g)
        }
    }
    fn preview(&self) -> Option<Mark> {
        match self.gesture.as_ref()?.drag {
            Drag::Ink(m) if m.from != m.to => Some(m),
            _ => None,
        }
    }
    fn edit(&mut self, op: u32, value: f64) {
        let Some(i) = self.selected else { return };
        if self.gesture.is_some() {
            return;
        }
        let before = self.doc.clone();
        let m = &mut self.doc.marks[i].mark;
        match op {
            1 if m.kind != MOSAIC => m.color = value as u32,
            2 if m.kind == MOSAIC => m.size = value,
            2 => {
                m.size = if m.kind == TEXT {
                    value.clamp(10., 96.)
                } else {
                    value.clamp(1., 16.)
                }
            }
            3 if m.kind == ARROW => std::mem::swap(&mut m.from, &mut m.to),
            4 => {
                self.doc.marks.remove(i);
                self.selected = None;
            }
            5 => *m = m.shifted(value, 0.),
            6 => *m = m.shifted(0., value),
            _ => return,
        }
        self.changed(before);
    }
    fn text(&mut self, p: Point, color: u32, size: f64, text: CString, replace: bool) {
        let existing = self
            .selected
            .filter(|&i| replace && self.doc.marks[i].mark.kind == TEXT);
        if text.is_empty() {
            if existing.is_some() {
                self.edit(4, 0.)
            }
            return;
        }
        let before = self.doc.clone();
        let mark = Mark {
            from: p,
            to: p,
            color,
            size,
            kind: TEXT,
            title: text.as_ptr(),
        };
        let item = Annotation {
            mark,
            _text: Some(Rc::new(text)),
        };
        if let Some(i) = existing {
            if self.doc.marks[i]._text == item._text
                && self.doc.marks[i].mark.size == size
                && self.doc.marks[i].mark.color == color
            {
                return;
            }
            self.doc.marks[i] = item;
        } else {
            self.selected = Some(self.doc.marks.len());
            self.doc.marks.push(item);
        }
        self.changed(before);
    }
}
thread_local! {static EDITOR: RefCell<Editor> = RefCell::default();}
#[repr(C)]
struct Snapshot {
    selection: Rect,
    count: usize,
    revision: u64,
    selected: isize,
    dragging: bool,
    can_undo: bool,
}
#[unsafe(no_mangle)]
extern "C" fn snapshot() -> Snapshot {
    EDITOR.with_borrow(|e| Snapshot {
        selection: e.doc.selection,
        count: e.doc.marks.len() + usize::from(e.preview().is_some()),
        revision: e.revision,
        selected: e.selected.map_or(-1, |i| i as isize),
        dragging: e.gesture.is_some(),
        can_undo: !e.history.is_empty(),
    })
}
#[unsafe(no_mangle)]
extern "C" fn reset_editor() {
    EDITOR.with_borrow_mut(|e| *e = Editor::default());
}
#[unsafe(no_mangle)]
extern "C" fn start_drag(
    p: Point,
    tool: u32,
    color: u32,
    size: f64,
    double: bool,
    text_hit: isize,
) -> u32 {
    EDITOR.with_borrow_mut(|e| e.begin(p, tool, color, size, double, text_hit))
}
#[unsafe(no_mangle)]
extern "C" fn update_drag(p: Point, end: bool, snap: bool) {
    EDITOR.with_borrow_mut(|e| e.update(p, end, snap));
}
#[unsafe(no_mangle)]
extern "C" fn deselect() {
    EDITOR.with_borrow_mut(|e| e.selected = None);
}
#[unsafe(no_mangle)]
extern "C" fn edit_mark(op: u32, value: f64) {
    EDITOR.with_borrow_mut(|e| e.edit(op, value));
}
#[unsafe(no_mangle)]
extern "C" fn undo_mark() {
    EDITOR.with_borrow_mut(Editor::undo);
}
#[unsafe(no_mangle)]
extern "C" fn add_text(p: Point, color: u32, size: f64, text: *const c_char, replace: bool) {
    // NSString.UTF8String stays alive until return; keep an owned copy.
    let text = unsafe { CStr::from_ptr(text) }.to_owned();
    EDITOR.with_borrow_mut(|e| e.text(p, color, size, text, replace));
}
// Borrowed title is read synchronously by the renderer, before any edits.
#[unsafe(no_mangle)]
extern "C" fn mark_at(i: usize) -> Mark {
    EDITOR.with_borrow(|e| {
        e.doc
            .marks
            .get(i)
            .map(|a| a.mark)
            .or_else(|| e.preview())
            .unwrap_or_default()
    })
}
#[cfg(test)]
mod tests {
    use super::*;
    fn p(x: f64, y: f64) -> Point {
        Point { x, y }
    }
    fn drag(e: &mut Editor, a: Point, b: Point, tool: u32) {
        e.begin(a, tool, 0, 3., false, -1);
        e.update(b, false, false);
        e.update(b, true, false);
    }
    #[test]
    fn move_and_crop() {
        let mut e = Editor::default();
        drag(&mut e, p(-100., 0.), p(100., 100.), SELECT);
        drag(&mut e, p(-40., 20.), p(40., 50.), RECT);
        drag(&mut e, p(70., 40.), p(80., 60.), SELECT);
        assert_eq!(e.doc.marks[0].mark.from, p(-30., 40.));
        drag(&mut e, p(-90., 20.), p(0., 30.), SELECT);
        assert_eq!(e.doc.selection, between(p(0., 30.), p(110., 120.)));
        assert_eq!(e.doc.marks[0].mark.from, p(-30., 40.));
    }
    #[test]
    fn preview_and_undo() {
        let mut e = Editor::default();
        drag(&mut e, p(0., 0.), p(100., 100.), SELECT);
        drag(&mut e, p(10., 10.), p(80., 80.), RECT);
        e.begin(p(60., 40.), ARROW, 1, 3., false, -1);
        e.update(p(10., 10.), false, false);
        assert_eq!(e.preview().unwrap().color, 1);
        e.update(p(10., 10.), true, false);
        assert!(e.preview().is_none());
        assert_eq!(e.doc.marks.len(), 2);
        e.undo();
        assert_eq!(e.doc.marks[0].mark.kind, RECT);
        e.undo();
        e.undo();
        assert!(e.doc.marks.is_empty());
    }

    fn canvas() -> Editor {
        let mut e = Editor::default();
        drag(&mut e, p(0., 0.), p(500., 400.), SELECT);
        e
    }
    #[test]
    fn moving_and_resizing_a_box_does_not_move_capture() {
        let mut e = canvas();
        let selection = e.doc.selection;
        drag(&mut e, p(200., 180.), p(60., 30.), RECT);
        drag(&mut e, p(100., 100.), p(120., 95.), SELECT);
        assert_eq!(e.doc.marks[0].mark.from, p(220., 175.));
        drag(&mut e, p(220., 175.), p(260., 200.), SELECT);
        assert_eq!(e.doc.marks[0].mark.to, p(260., 200.));
        assert_eq!(e.doc.selection, selection);
        e.undo();
        assert_eq!(e.doc.marks[0].mark.from, p(220., 175.));
        e.undo();
        assert_eq!(e.doc.marks[0].mark.from, p(200., 180.));
    }
    #[test]
    fn mosaic_preview_independent_grain_move_resize_and_undo() {
        let mut e = canvas();
        e.begin(p(10., 10.), MOSAIC, 0, 6., false, -1);
        e.update(p(10., 60.), true, false);
        assert!(e.doc.marks.is_empty());
        for (x, size) in [(10., 6.), (200., 12.)] {
            let end = p(x + 80., 90.);
            e.begin(p(x, 10.), MOSAIC, 0, size, false, -1);
            e.update(end, false, false);
            assert_eq!(e.preview().unwrap().size, size);
            e.update(end, true, false);
        }
        e.edit(2, 24.);
        assert_eq!(e.doc.marks[0].mark.size, 6.);
        assert_eq!(e.doc.marks[1].mark.size, 24.);
        drag(&mut e, p(240., 50.), p(260., 50.), SELECT);
        assert_eq!(e.doc.marks[1].mark.from, p(220., 10.));
        drag(&mut e, p(300., 90.), p(310., 100.), SELECT);
        assert_eq!(e.doc.marks[1].mark.to, p(310., 100.));
        e.edit(4, 0.);
        assert_eq!(e.doc.marks.len(), 1);
        for _ in 0..4 {
            e.undo();
        }
        assert_eq!(e.doc.marks[1].mark.size, 12.);
        assert_eq!(e.doc.marks[1].mark.to, p(280., 90.));
    }
    #[test]
    fn reverse_snap_and_adjust_arrow() {
        let mut e = canvas();
        drag(&mut e, p(180., 100.), p(50., 200.), ARROW);
        e.edit(3, 0.);
        assert_eq!(e.doc.marks[0].mark.to, p(180., 100.));
        e.begin(p(180., 100.), SELECT, 0, 3., false, -1);
        e.update(p(300., 202.), true, true);
        assert_eq!(e.doc.marks[0].mark.to, p(300., 200.));
        drag(&mut e, p(50., 200.), p(80., 180.), SELECT);
        assert_eq!(e.doc.marks[0].mark.from, p(80., 180.));
        e.edit(2, 7.);
        assert_eq!(e.doc.marks[0].mark.size, 7.);
        e.undo();
        assert_eq!(e.doc.marks[0].mark.size, 3.);
    }
    #[test]
    fn enclosed_text_edit_delete_and_undo() {
        let mut e = canvas();
        let pos = p(80., 150.);
        e.text(pos, 0, 20., CString::new("看这里").unwrap(), false);
        drag(&mut e, p(30., 20.), p(200., 300.), RECT);
        assert_eq!(e.begin(pos, SELECT, 0, 3., true, 0), TEXT);
        e.text(pos, 1, 32., CString::new("Updated").unwrap(), true);
        assert_eq!(e.doc.marks.len(), 2);
        assert_eq!(e.doc.marks[0].mark.size, 32.);
        e.edit(4, 0.);
        assert_eq!(e.doc.marks.len(), 1);
        e.undo();
        assert_eq!(
            e.doc.marks[0]._text.as_ref().unwrap().as_bytes(),
            b"Updated"
        );
        e.undo();
        assert_eq!(
            e.doc.marks[0]._text.as_ref().unwrap().as_bytes(),
            "看这里".as_bytes()
        );
        assert_eq!(e.doc.marks[0].mark.size, 20.);
    }
    #[test]
    fn empty_double_click_finishes_and_outside_click_preserves_marks() {
        let mut e = canvas();
        drag(&mut e, p(10., 20.), p(100., 100.), RECT);
        drag(&mut e, p(-10., 0.), p(-10., 0.), SELECT);
        assert_eq!(e.doc.marks.len(), 1);
        assert_eq!(e.begin(p(300., 300.), SELECT, 0, 3., true, -1), FINISH);
    }
}
