#[repr(C)]
#[derive(Clone, Copy, Default, Debug, PartialEq)]
pub(crate) struct Point {
    pub(crate) x: f64,
    pub(crate) y: f64,
}

#[repr(C)]
#[derive(Clone, Copy, Default, Debug, PartialEq)]
pub(crate) struct Rect {
    pub(crate) x: f64,
    pub(crate) y: f64,
    pub(crate) w: f64,
    pub(crate) h: f64,
}

#[unsafe(no_mangle)]
pub(crate) extern "C" fn between(a: Point, b: Point) -> Rect {
    Rect {
        x: a.x.min(b.x),
        y: a.y.min(b.y),
        w: (a.x - b.x).abs(),
        h: (a.y - b.y).abs(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn reverse_drag() {
        let r = between(Point { x: 80., y: 22. }, Point { x: -20., y: -10. });
        assert_eq!(
            r,
            Rect {
                x: -20.,
                y: -10.,
                w: 100.,
                h: 32.
            }
        );
    }
}

impl Rect {
    pub(crate) fn right(self) -> f64 {
        self.x + self.w
    }
    pub(crate) fn top(self) -> f64 {
        self.y + self.h
    }

    fn clip(self, other: Self) -> Option<Self> {
        let x = self.x.max(other.x);
        let y = self.y.max(other.y);
        let w = self.right().min(other.right()) - x;
        let h = self.top().min(other.top()) - y;
        (w > 0. && h > 0.).then_some(Self { x, y, w, h })
    }

    // Quantize edges in the same coordinate system, never round widths independently.
    fn relative(self, frame: Self, scale: f64, flip: bool) -> Self {
        let x = ((self.x - frame.x) * scale).round();
        let right = ((self.right() - frame.x) * scale).round();
        let (bottom, top) = if flip {
            (frame.top() - self.top(), frame.top() - self.y)
        } else {
            (self.y - frame.y, self.top() - frame.y)
        };
        let y = (bottom * scale).round();
        Self {
            x,
            y,
            w: right - x,
            h: (top * scale).round() - y,
        }
    }
}

#[repr(C)]
#[derive(Default)]
struct Tile {
    source: Rect,
    destination: Rect,
}

#[unsafe(no_mangle)]
extern "C" fn plan_tile(
    selection: Rect,
    screen: Rect,
    input_scale: f64,
    output_scale: f64,
) -> Tile {
    let Some(piece) = selection.clip(screen) else {
        return Tile::default();
    };
    Tile {
        // CGImage cropping starts at the top, bitmap contexts and AppKit at the bottom.
        source: piece.relative(screen, input_scale, true),
        destination: piece.relative(selection, output_scale, false),
    }
}

#[cfg(test)]
mod layout {
    use super::*;
    fn rect(x: f64, y: f64, w: f64, h: f64) -> Rect {
        Rect { x, y, w, h }
    }
    #[test]
    fn retina_crop() {
        let tile = plan_tile(
            rect(30., 20., 300., 200.),
            rect(0., 0., 1024., 768.),
            2.,
            2.,
        );
        assert_eq!(tile.source, rect(60., 1096., 600., 400.));
        assert_eq!(tile.destination, rect(0., 0., 600., 400.));
    }
    #[test]
    fn portrait_negative_origin_with_gap() {
        let tile = plan_tile(
            rect(-50., -300., 80., 200.),
            rect(-800., -240., 800., 1440.),
            1.,
            2.,
        );
        assert_eq!(tile.source, rect(750., 1300., 50., 140.));
        assert_eq!(tile.destination, rect(0., 120., 100., 280.));
    }
    #[test]
    fn mixed_scales() {
        let r = rect(-100., 10., 200., 100.);
        let a = plan_tile(r, rect(-1000., 0., 1000., 800.), 1., 2.);
        let b = plan_tile(r, rect(0., 0., 1440., 900.), 2., 2.);
        assert_eq!(a.source, rect(900., 690., 100., 100.));
        assert_eq!(b.source, rect(0., 1580., 200., 200.));
        assert_eq!(a.destination.right(), b.destination.x);
        assert_eq!(b.destination, rect(200., 0., 200., 200.));
    }
    #[test]
    fn fractional_boundary() {
        let r = rect(-3., 0., 6., 10.);
        let a = plan_tile(r, rect(-10., 0., 10., 10.), 1., 1.5);
        let b = plan_tile(r, rect(0., 0., 10., 10.), 1.5, 1.5);
        assert_eq!(a.destination.right(), b.destination.x);
        assert_eq!(b.destination.right(), 9.);
    }
}
