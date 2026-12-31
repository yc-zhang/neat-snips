//! The editor lives on the AppKit thread. Coordinates are global, y up.
//! Drag updates are always recomputed from the original mouse-down position.
use crate::scene::{Point, Rect, between};
use std::{
    cell::RefCell,
    ffi::{CStr, CString, c_char},
};

const SELECT: u32 = 0;
const RECT: u32 = 1;
const ARROW: u32 = 2;
const TEXT: u32 = 3;

#[derive(Clone, Copy, Default)]
#[repr(C)]
struct Mark {
    from: Point,
    to: Point,
    kind: u32,
    color: u32,
    title: *const c_char,
}
struct Annotation {
    mark: Mark,
    _text: Option<CString>,
}

#[derive(Clone, Copy)]
enum Drag {
    New,
    Move,
    Resize(i8, i8),
    Ink(Mark),
}
#[derive(Clone, Copy)]
struct Gesture {
    drag: Drag,
    start: Point,
    original: Rect,
}
#[derive(Default)]
struct Editor {
    selection: Rect,
    marks: Vec<Annotation>,
    gesture: Option<Gesture>,
    revision: u64,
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
}

impl Editor {
    fn begin(&mut self, p: Point, tool: u32, color: u32, double: bool) -> u32 {
        let r = self.selection;
        let inside = r.contains(p);
        let (x, y) = r.handle(p);
        let drag = if inside && tool == TEXT {
            return TEXT;
        } else if inside && matches!(tool, RECT | ARROW) {
            Drag::Ink(Mark {
                kind: tool,
                color,
                from: p,
                to: p,
                ..Default::default()
            })
        } else if inside && double && tool == SELECT {
            return 4;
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
            original: r,
        });
        0
    }
    fn update(&mut self, p: Point, end: bool) {
        let Some(Gesture {
            drag,
            start,
            original: r,
        }) = self.gesture
        else {
            return;
        };
        let old = self.selection;
        match drag {
            Drag::New => {
                self.selection = between(start, p);
                self.marks.clear();
            }
            Drag::Move => {
                self.selection = Rect {
                    x: r.x + p.x - start.x,
                    y: r.y + p.y - start.y,
                    ..r
                };
                for item in &mut self.marks {
                    for q in [&mut item.mark.from, &mut item.mark.to] {
                        q.x += self.selection.x - old.x;
                        q.y += self.selection.y - old.y;
                    }
                }
            }
            Drag::Resize(x, y) => {
                let mut a = Point { x: r.x, y: r.y };
                let mut b = Point {
                    x: r.right(),
                    y: r.top(),
                };
                if x < 0 {
                    a.x = (r.x + p.x - start.x).min(b.x - 1.)
                }
                if y < 0 {
                    a.y = (r.y + p.y - start.y).min(b.y - 1.)
                }
                if x > 0 {
                    b.x = (r.right() + p.x - start.x).max(a.x + 1.)
                }
                if y > 0 {
                    b.y = (r.top() + p.y - start.y).max(a.y + 1.)
                }
                self.selection = between(a, b);
            }
            Drag::Ink(mut mark) => {
                mark.to = p;
                if end {
                    if start != p {
                        self.marks.push(Annotation { mark, _text: None });
                        self.revision += 1;
                    }
                } else if let Some(g) = &mut self.gesture {
                    g.drag = Drag::Ink(mark)
                }
            }
        }
        if old != self.selection {
            self.revision += 1;
        }
        if end {
            self.gesture = None;
        }
    }
    fn undo(&mut self) {
        if self.marks.pop().is_some() {
            self.revision += 1;
        }
    }
    fn preview(&self) -> Option<Mark> {
        match self.gesture?.drag {
            Drag::Ink(mark) if mark.from != mark.to => Some(mark),
            _ => None,
        }
    }
}
thread_local! {static EDITOR: RefCell<Editor> = RefCell::default();}

#[repr(C)]
struct Snapshot {
    selection: Rect,
    count: usize,
    revision: u64,
    dragging: bool,
}
#[unsafe(no_mangle)]
extern "C" fn snapshot() -> Snapshot {
    EDITOR.with_borrow(|e| Snapshot {
        selection: e.selection,
        count: e.marks.len() + usize::from(e.preview().is_some()),
        revision: e.revision,
        dragging: e.gesture.is_some(),
    })
}
#[unsafe(no_mangle)]
extern "C" fn reset_editor() {
    EDITOR.with_borrow_mut(|e| *e = Editor::default());
}
#[unsafe(no_mangle)]
extern "C" fn start_drag(p: Point, tool: u32, color: u32, double: bool) -> u32 {
    EDITOR.with_borrow_mut(|e| e.begin(p, tool, color, double))
}
#[unsafe(no_mangle)]
extern "C" fn update_drag(p: Point, end: bool) {
    EDITOR.with_borrow_mut(|e| e.update(p, end));
}
#[unsafe(no_mangle)]
extern "C" fn undo_mark() {
    EDITOR.with_borrow_mut(Editor::undo);
}
#[unsafe(no_mangle)]
extern "C" fn add_text(p: Point, color: u32, text: *const c_char) {
    // NSString.UTF8String stays alive throughout this call. Own the copy until undo/reset.
    let text = unsafe { CStr::from_ptr(text) }.to_owned();
    if text.is_empty() {
        return;
    }
    EDITOR.with_borrow_mut(|e| {
        let mark = Mark {
            from: p,
            to: p,
            color,
            kind: TEXT,
            title: text.as_ptr(),
        };
        e.marks.push(Annotation {
            mark,
            _text: Some(text),
        });
        e.revision += 1;
    });
}
// Borrowed title is read synchronously by the renderer, before any edits.
#[unsafe(no_mangle)]
extern "C" fn mark_at(i: usize) -> Mark {
    EDITOR.with_borrow(|e| {
        e.marks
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
        e.begin(a, tool, 0, false);
        e.update(b, false);
        e.update(b, true);
    }
    #[test]
    fn move_and_crop() {
        let mut e = Editor::default();
        drag(&mut e, p(-100., 0.), p(100., 100.), SELECT);
        drag(&mut e, p(-40., 20.), p(40., 50.), RECT);
        drag(&mut e, p(0., 40.), p(10., 60.), SELECT);
        assert_eq!(e.marks[0].mark.from, p(-30., 40.));
        drag(&mut e, p(-90., 20.), p(0., 30.), SELECT);
        assert_eq!(e.selection, between(p(0., 30.), p(110., 120.)));
        assert_eq!(e.marks[0].mark.from, p(-30., 40.));
    }
    #[test]
    fn preview_and_undo() {
        let mut e = Editor::default();
        drag(&mut e, p(0., 0.), p(100., 100.), SELECT);
        drag(&mut e, p(10., 10.), p(80., 80.), RECT);
        e.begin(p(60., 40.), ARROW, 1, false);
        e.update(p(10., 10.), false);
        assert_eq!(e.preview().unwrap().color, 1);
        e.update(p(10., 10.), true);
        assert!(e.preview().is_none());
        assert_eq!(e.marks.len(), 2);
        e.undo();
        assert_eq!(e.marks[0].mark.kind, RECT);
        e.undo();
        e.undo();
        assert!(e.marks.is_empty());
    }
}
