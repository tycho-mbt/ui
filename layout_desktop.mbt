// M2 Qt-style desktop layout: GridLayout (track sizes + row/column spanning) and
// SplitView (interactive draggable panes). Both lay children out under tight cell
// constraints, so each pane is a natural relayout boundary.

///|
/// Track sizing for GridLayout (Qt QGridLayout / CSS Grid).
#derive(Eq, Debug)
pub(all) enum TrackSize {
  Fixed(Float)
  Fr(Float)
  Auto
  MinMax(Float, Float)
}

///|
/// Placement of a grid child with optional row/column spanning.
#derive(Eq, Debug)
pub(all) struct GridPlacement {
  row : Int
  col : Int
  row_span : Int
  col_span : Int
}

///|
pub fn GridPlacement::new(
  row : Int,
  col : Int,
  row_span? : Int = 1,
  col_span? : Int = 1,
) -> GridPlacement {
  { row, col, row_span, col_span }
}

///|
/// Controls pane ratios and collapsed state for SplitView.
pub struct SplitController {
  ratios : Signal[Array[Float]]
  collapsed : Signal[Array[Bool]]
}

///|
pub fn SplitController::new(ratios : Array[Float]) -> SplitController {
  let n = ratios.length()
  let collapsed : Array[Bool] = []
  for _i = 0; _i < n; _i = _i + 1 {
    collapsed.push(false)
  }
  { ratios: Signal::new(ratios), collapsed: Signal::new(collapsed) }
}

///|
pub fn SplitController::set_ratio(
  self : SplitController,
  index : Int,
  value : Float,
) -> Unit {
  self.ratios.update(fn(arr) {
    let next = arr.copy()
    if index >= 0 && index < next.length() {
      next[index] = value
    }
    next
  })
}

///|
/// A grid layout with explicit column/row tracks and spanning placements.
pub fn grid_layout(
  key? : Key,
  columns~ : Array[TrackSize],
  rows? : Array[TrackSize] = [],
  row_gap? : Float = (0.0 : Float),
  col_gap? : Float = (0.0 : Float),
  children : Array[(GridPlacement, Widget)],
) -> Widget {
  let placements : Array[GridPlacement] = []
  let widgets : Array[Widget] = []
  for (p, w) in children {
    placements.push(p)
    widgets.push(w)
  }
  { key, kind: WidgetKind::GridLayoutNode(columns, rows, row_gap, col_gap, placements, widgets) }
}

///|
/// A draggable multi-pane splitter (Qt QSplitter).
pub fn split_view(
  key? : Key,
  axis? : Axis = Axis::Horizontal,
  controller~ : SplitController,
  min_sizes? : Array[Float] = [],
  handle_thickness? : Float = (6.0 : Float),
  children : Array[Widget],
) -> Widget {
  { key, kind: WidgetKind::SplitViewNode(axis, controller, min_sizes, handle_thickness, children) }
}

///|
fn resolve_tracks(
  tracks : Array[TrackSize],
  count : Int,
  available : Float,
  gap : Float,
  intrinsic : (Int) -> Float,
) -> Array[Float] {
  let n = if count > 0 { count } else { 1 }
  let sizes : Array[Float] = []
  let mut fixed_total = (0.0 : Float)
  let mut fr_total = (0.0 : Float)
  for i = 0; i < n; i = i + 1 {
    let t = if i < tracks.length() { tracks[i] } else { TrackSize::Auto }
    match t {
      TrackSize::Fixed(v) => {
        sizes.push(v)
        fixed_total = fixed_total + v
      }
      TrackSize::MinMax(lo, hi) => {
        let v = @tmath.clamp_f(intrinsic(i), lo, hi)
        sizes.push(v)
        fixed_total = fixed_total + v
      }
      TrackSize::Auto => {
        let v = intrinsic(i)
        sizes.push(v)
        fixed_total = fixed_total + v
      }
      TrackSize::Fr(w) => {
        sizes.push((0.0 : Float))
        fr_total = fr_total + w
      }
    }
  }
  let gaps = if n > 1 { gap * Float::from_int(n - 1) } else { (0.0 : Float) }
  let remaining = @tmath.max_f((0.0 : Float), available - fixed_total - gaps)
  if fr_total > (0.0 : Float) {
    for i = 0; i < n; i = i + 1 {
      let t = if i < tracks.length() { tracks[i] } else { TrackSize::Auto }
      match t {
        TrackSize::Fr(w) => sizes[i] = remaining * w / fr_total
        _ => ()
      }
    }
  }
  sizes
}

///|
fn track_offset(sizes : Array[Float], gap : Float, index : Int, span : Int) -> (Float, Float) {
  let mut off = (0.0 : Float)
  for i = 0; i < index && i < sizes.length(); i = i + 1 {
    off = off + sizes[i] + gap
  }
  let mut extent = (0.0 : Float)
  for i = index; i < index + span && i < sizes.length(); i = i + 1 {
    extent = extent + sizes[i]
    if i > index {
      extent = extent + gap
    }
  }
  (off, extent)
}

///|
pub fn RenderNode::layout_grid(self : RenderNode, constraints : BoxConstraints) -> @t2d.Size {
  let (cols, rows, row_gap, col_gap, placements) = match self.kind {
    RenderKind::GridLayout(c, r, rg, cg, p) => (c, r, rg, cg, p)
    _ => return constraints.constrain(@t2d.Size::zero())
  }
  let avail_w = if constraints.has_bounded_width() { constraints.max_width } else { (1.0e6 : Float) }
  let avail_h = if constraints.has_bounded_height() { constraints.max_height } else { (1.0e6 : Float) }
  let mut row_count = rows.length()
  for p in placements {
    if p.row + p.row_span > row_count {
      row_count = p.row + p.row_span
    }
  }
  let col_sizes = resolve_tracks(cols, cols.length(), avail_w, col_gap, fn(c) {
    let mut m = (0.0 : Float)
    for i = 0; i < self.children.length(); i = i + 1 {
      let p = if i < placements.length() { placements[i] } else { GridPlacement::new(0, i) }
      if p.col == c && p.col_span == 1 {
        let w = self.children[i].compute_max_intrinsic_width(avail_h)
        if w > m { m = w }
      }
    }
    m
  })
  let row_sizes = resolve_tracks(rows, row_count, avail_h, row_gap, fn(r) {
    let mut m = (0.0 : Float)
    for i = 0; i < self.children.length(); i = i + 1 {
      let p = if i < placements.length() { placements[i] } else { GridPlacement::new(0, i) }
      if p.row == r && p.row_span == 1 {
        let h = self.children[i].compute_max_intrinsic_height(avail_w)
        if h > m { m = h }
      }
    }
    m
  })
  let mut total_w = (0.0 : Float)
  for i = 0; i < col_sizes.length(); i = i + 1 {
    total_w = total_w + col_sizes[i]
    if i > 0 { total_w = total_w + col_gap }
  }
  let mut total_h = (0.0 : Float)
  for i = 0; i < row_sizes.length(); i = i + 1 {
    total_h = total_h + row_sizes[i]
    if i > 0 { total_h = total_h + row_gap }
  }
  for i = 0; i < self.children.length(); i = i + 1 {
    let p = if i < placements.length() { placements[i] } else { GridPlacement::new(0, i) }
    let (x, w) = track_offset(col_sizes, col_gap, p.col, p.col_span)
    let (y, h) = track_offset(row_sizes, row_gap, p.row, p.row_span)
    let _ = self.children[i].layout(BoxConstraints::tight(@t2d.Size::new(w, h)))
    self.children[i].offset = @t2d.Point::new(x, y)
  }
  constraints.constrain(@t2d.Size::new(total_w, total_h))
}

///|
pub fn RenderNode::layout_split(self : RenderNode, constraints : BoxConstraints) -> @t2d.Size {
  let (axis, controller, min_sizes, handle) = match self.kind {
    RenderKind::SplitView(a, c, m, h) => (a, c, m, h)
    _ => return constraints.constrain(@t2d.Size::zero())
  }
  let self_sz = constraints.constrain(
    @t2d.Size::new(
      if constraints.has_bounded_width() { constraints.max_width } else { (400.0 : Float) },
      if constraints.has_bounded_height() { constraints.max_height } else { (400.0 : Float) },
    ),
  )
  let n = self.children.length()
  if n == 0 {
    return self_sz
  }
  let main_extent = match axis {
    Axis::Horizontal => self_sz.width
    Axis::Vertical => self_sz.height
  }
  let cross_extent = match axis {
    Axis::Horizontal => self_sz.height
    Axis::Vertical => self_sz.width
  }
  let handles_total = if n > 1 { handle * Float::from_int(n - 1) } else { (0.0 : Float) }
  let available = @tmath.max_f((0.0 : Float), main_extent - handles_total)
  let ratios = controller.ratios.peek()
  let mut ratio_sum = (0.0 : Float)
  for i = 0; i < n; i = i + 1 {
    ratio_sum = ratio_sum + (if i < ratios.length() { ratios[i] } else { (1.0 : Float) })
  }
  if ratio_sum <= (0.0 : Float) {
    ratio_sum = Float::from_int(n)
  }
  let mut cursor = (0.0 : Float)
  for i = 0; i < n; i = i + 1 {
    let r = if i < ratios.length() { ratios[i] } else { (1.0 : Float) }
    let mut pane_main = available * r / ratio_sum
    let min_sz = if i < min_sizes.length() { min_sizes[i] } else { (0.0 : Float) }
    if pane_main < min_sz {
      pane_main = min_sz
    }
    let cc = match axis {
      Axis::Horizontal =>
        BoxConstraints::tight(@t2d.Size::new(pane_main, cross_extent))
      Axis::Vertical =>
        BoxConstraints::tight(@t2d.Size::new(cross_extent, pane_main))
    }
    let _ = self.children[i].layout(cc)
    self.children[i].offset = match axis {
      Axis::Horizontal => @t2d.Point::new(cursor, (0.0 : Float))
      Axis::Vertical => @t2d.Point::new((0.0 : Float), cursor)
    }
    cursor = cursor + pane_main + handle
  }
  self_sz
}

///|
/// Shift the boundary between pane `index` and `index+1` by a main-axis delta,
/// honoring min_sizes. Used by SplitView handle dragging.
pub fn shift_split_ratio(
  controller : SplitController,
  index : Int,
  delta_main : Float,
  main_extent : Float,
  handle : Float,
  min_sizes : Array[Float],
  pane_count : Int,
) -> Unit {
  if pane_count < 2 || index < 0 || index >= pane_count - 1 {
    return
  }
  let handles_total = handle * Float::from_int(pane_count - 1)
  let available = @tmath.max_f((1.0 : Float), main_extent - handles_total)
  controller.ratios.update(fn(arr) {
    let next = arr.copy()
    while next.length() < pane_count {
      next.push((1.0 : Float))
    }
    let mut sum = (0.0 : Float)
    for r in next {
      sum = sum + r
    }
    if sum <= (0.0 : Float) {
      sum = Float::from_int(pane_count)
    }
    let dr = delta_main / available * sum
    let min_a = if index < min_sizes.length() { min_sizes[index] / available * sum } else { (0.0 : Float) }
    let min_b = if index + 1 < min_sizes.length() { min_sizes[index + 1] / available * sum } else { (0.0 : Float) }
    let pair = next[index] + next[index + 1]
    let mut na = next[index] + dr
    na = @tmath.clamp_f(na, min_a, @tmath.max_f(min_a, pair - min_b))
    next[index] = na
    next[index + 1] = pair - na
    next
  })
}