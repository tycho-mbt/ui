// M2 Sliver viewport render engine: RenderViewport drives sequential sliver layout
// with a shared scroll offset, pinned persistent headers, and a cache extent.
// Slivers report SliverGeometry; box children inside slivers are laid out and
// positioned in viewport space.

///|
fn sliver_main(size : @t2d.Size, axis : Axis) -> Float {
  match axis {
    Axis::Vertical => size.height
    Axis::Horizontal => size.width
  }
}

///|
fn sliver_cross(size : @t2d.Size, axis : Axis) -> Float {
  match axis {
    Axis::Vertical => size.width
    Axis::Horizontal => size.height
  }
}

///|
fn sliver_point(main : Float, cross : Float, axis : Axis) -> @t2d.Point {
  match axis {
    Axis::Vertical => @t2d.Point::new(cross, main)
    Axis::Horizontal => @t2d.Point::new(main, cross)
  }
}

///|
fn sliver_box_constraints(
  cross_extent : Float,
  main_extent : Float?,
  axis : Axis,
) -> BoxConstraints {
  let main_min = match main_extent {
    Some(m) => m
    None => (0.0 : Float)
  }
  let main_max = match main_extent {
    Some(m) => m
    None => INF
  }
  match axis {
    Axis::Vertical =>
      BoxConstraints::new(
        min_width=cross_extent,
        max_width=cross_extent,
        min_height=main_min,
        max_height=main_max,
      )
    Axis::Horizontal =>
      BoxConstraints::new(
        min_width=main_min,
        max_width=main_max,
        min_height=cross_extent,
        max_height=cross_extent,
      )
  }
}

///|
/// Total logical scroll extent of a sliver (used to size the scroll range).
fn RenderNode::sliver_scroll_extent(self : RenderNode) -> Float {
  match self.kind {
    RenderKind::SliverFixedExtentList(count, extent, _) =>
      Float::from_int(count) * extent
    RenderKind::SliverList(count, estimate, _) => {
      let mut total = (0.0 : Float)
      for i = 0; i < count; i = i + 1 {
        let e = if i < self.sliver_item_extents.length() && self.sliver_item_extents[i] > (0.0 : Float) {
          self.sliver_item_extents[i]
        } else {
          estimate
        }
        total = total + e
      }
      total
    }
    RenderKind::SliverGrid(cross_count, main_extent, main_spacing, _, count_ctrl) => {
      let count = sliver_grid_count(count_ctrl)
      let cc = if cross_count > 0 { cross_count } else { 1 }
      let rows = (count + cc - 1) / cc
      if rows > 0 {
        Float::from_int(rows) * main_extent + Float::from_int(rows - 1) * main_spacing
      } else {
        (0.0 : Float)
      }
    }
    RenderKind::SliverPersistentHeader(_, _, max_extent) => max_extent
    RenderKind::SliverPadding(ins) =>
      match self.child_or_zero() {
        Some(c) => c.sliver_scroll_extent() + ins.top + ins.bottom
        None => ins.top + ins.bottom
      }
    RenderKind::SliverToBoxAdapter =>
      match self.child_or_zero() {
        Some(c) => sliver_main(c.size, Axis::Vertical)
        None => (0.0 : Float)
      }
    _ => (0.0 : Float)
  }
}

///|
// SliverGrid stores its item count in the controller's max_extent slot is not
// available; instead the grid widget encodes count via a dedicated signal. To
// keep the render kind compact we recover count from list_indices length set by
// the element materializer.
fn sliver_grid_count(ctrl : ScrollController) -> Int {
  ctrl.item_count
}

///|
/// Lay out a viewport: size to constraints, then drive each sliver child with
/// accumulated scroll offset and remaining paint extent.
pub fn RenderNode::layout_viewport(
  self : RenderNode,
  constraints : BoxConstraints,
) -> @t2d.Size {
  let (ctrl, axis, cache_extent) = match self.kind {
    RenderKind::SliverViewport(c, a, ce) => (c, a, ce)
    _ => return constraints.constrain(@t2d.Size::zero())
  }
  let self_sz = constraints.constrain(
    @t2d.Size::new(
      if constraints.has_bounded_width() { constraints.max_width } else { (400.0 : Float) },
      if constraints.has_bounded_height() { constraints.max_height } else { (400.0 : Float) },
    ),
  )
  let viewport_extent = sliver_main(self_sz, axis)
  let cross_extent = sliver_cross(self_sz, axis)
  let pixels = ctrl.offset.peek()
  let mut preceding = (0.0 : Float)
  let mut scroll_offset = pixels
  let mut remaining_paint = viewport_extent
  let mut overlap = (0.0 : Float)
  for sliver in self.children {
    let sc = SliverConstraints::new(
      axis~,
      scroll_offset=@tmath.max_f((0.0 : Float), scroll_offset),
      preceding_scroll_extent=preceding,
      overlap~,
      remaining_paint_extent=@tmath.max_f((0.0 : Float), remaining_paint),
      cross_axis_extent=cross_extent,
      viewport_main_axis_extent=viewport_extent,
      cache_origin=-cache_extent,
      remaining_cache_extent=@tmath.max_f((0.0 : Float), remaining_paint) + cache_extent,
    )
    let geom = sliver.layout_sliver(sc)
    let layout_off = preceding - pixels + geom.paint_origin
    sliver.offset = sliver_point(layout_off, (0.0 : Float), axis)
    preceding = preceding + geom.layout_extent
    scroll_offset = scroll_offset - geom.layout_extent
    remaining_paint = remaining_paint - geom.paint_extent
    overlap = if geom.has_visual_overflow { geom.paint_extent } else { (0.0 : Float) }
  }
  ctrl.viewport_extent = viewport_extent
  ctrl.max_extent = @tmath.max_f((0.0 : Float), preceding - viewport_extent)
  self_sz
}

///|
/// Lay out a single sliver under sliver constraints, returning its geometry and
/// positioning its box children in sliver-local space.
pub fn RenderNode::layout_sliver(
  self : RenderNode,
  sc : SliverConstraints,
) -> SliverGeometry {
  let axis = sc.axis
  match self.kind {
    RenderKind::SliverToBoxAdapter => {
      if self.children.length() == 0 {
        return SliverGeometry::zero()
      }
      let child = self.children[0]
      let csz = child.layout(sliver_box_constraints(sc.cross_axis_extent, None, axis))
      let extent = sliver_main(csz, axis)
      child.offset = sliver_point(-sc.scroll_offset, (0.0 : Float), axis)
      let paint = @tmath.clamp_f(extent - sc.scroll_offset, (0.0 : Float), sc.remaining_paint_extent)
      SliverGeometry::new(
        scroll_extent=extent,
        paint_extent=paint,
        layout_extent=extent,
        max_paint_extent=extent,
        cache_extent=extent,
        has_visual_overflow=extent > sc.remaining_paint_extent,
      )
    }
    RenderKind::SliverPadding(ins) => {
      if self.children.length() == 0 {
        return SliverGeometry::zero()
      }
      let child = self.children[0]
      let pad_main = ins.top + ins.bottom
      let inner = SliverConstraints::new(
        axis~,
        scroll_offset=@tmath.max_f((0.0 : Float), sc.scroll_offset - ins.top),
        preceding_scroll_extent=sc.preceding_scroll_extent,
        overlap=sc.overlap,
        remaining_paint_extent=@tmath.max_f((0.0 : Float), sc.remaining_paint_extent - pad_main),
        cross_axis_extent=@tmath.max_f((0.0 : Float), sc.cross_axis_extent - ins.left - ins.right),
        viewport_main_axis_extent=sc.viewport_main_axis_extent,
        cache_origin=sc.cache_origin,
        remaining_cache_extent=sc.remaining_cache_extent,
      )
      let g = child.layout_sliver(inner)
      child.offset = sliver_point(ins.top, ins.left, axis)
      SliverGeometry::new(
        scroll_extent=g.scroll_extent + pad_main,
        paint_extent=@tmath.min_f(g.paint_extent + pad_main, sc.remaining_paint_extent),
        layout_extent=g.layout_extent + pad_main,
        max_paint_extent=g.max_paint_extent + pad_main,
        cache_extent=g.cache_extent + pad_main,
        has_visual_overflow=g.has_visual_overflow,
      )
    }
    RenderKind::SliverFixedExtentList(count, extent, _) =>
      self.layout_sliver_list(count, extent, sc, false, None)
    RenderKind::SliverList(count, estimate, ctrl) =>
      self.layout_sliver_list(count, estimate, sc, true, Some(ctrl))
    RenderKind::SliverGrid(cross_count, main_extent, main_spacing, cross_spacing, ctrl) =>
      self.layout_sliver_grid(cross_count, main_extent, main_spacing, cross_spacing, ctrl.item_count, sc)
    RenderKind::SliverPersistentHeader(pinned, min_extent, max_extent) => {
      let extent = @tmath.clamp_f(max_extent - sc.scroll_offset, min_extent, max_extent)
      let paint = if pinned {
        @tmath.clamp_f(extent, min_extent, sc.remaining_paint_extent)
      } else {
        @tmath.clamp_f(max_extent - sc.scroll_offset, (0.0 : Float), sc.remaining_paint_extent)
      }
      if self.children.length() > 0 {
        let child = self.children[0]
        let _ = child.layout(sliver_box_constraints(sc.cross_axis_extent, Some(paint), axis))
        child.offset = @t2d.Point::zero()
      }
      let paint_origin = if pinned { sc.scroll_offset } else { (0.0 : Float) }
      SliverGeometry::new(
        scroll_extent=max_extent,
        paint_extent=paint,
        paint_origin=paint_origin,
        layout_extent=max_extent,
        max_paint_extent=max_extent,
        cache_extent=max_extent,
        has_visual_overflow=pinned && sc.scroll_offset > (0.0 : Float),
      )
    }
    _ => SliverGeometry::zero()
  }
}

///|
fn RenderNode::layout_sliver_list(
  self : RenderNode,
  count : Int,
  estimate : Float,
  sc : SliverConstraints,
  variable : Bool,
  ctrl : ScrollController?,
) -> SliverGeometry {
  let axis = sc.axis
  // Prefix offset of each materialized item.
  let extent_of = fn(i : Int) -> Float {
    if variable && i < self.sliver_item_extents.length() && self.sliver_item_extents[i] > (0.0 : Float) {
      self.sliver_item_extents[i]
    } else {
      estimate
    }
  }
  let mut total = (0.0 : Float)
  if variable {
    for i = 0; i < count; i = i + 1 {
      total = total + extent_of(i)
    }
  } else {
    total = Float::from_int(count) * estimate
  }
  // Position materialized children (window) by their index.
  let mut prefix = (0.0 : Float)
  let mut prefix_idx = 0
  for i = 0; i < self.children.length(); i = i + 1 {
    let child = self.children[i]
    let idx = if i < self.list_indices.length() { self.list_indices[i] } else { i }
    while prefix_idx < idx {
      prefix = prefix + extent_of(prefix_idx)
      prefix_idx = prefix_idx + 1
    }
    let e = extent_of(idx)
    let csz = child.layout(sliver_box_constraints(sc.cross_axis_extent, Some(e), axis))
    if variable {
      // Record measured extent for future prefix estimates.
      while self.sliver_item_extents.length() <= idx {
        self.sliver_item_extents.push((0.0 : Float))
      }
      let measured = sliver_main(csz, axis)
      let old = self.sliver_item_extents[idx]
      // scroll_offset_correction: when an item above the viewport changes height,
      // shift the scroll position so visible content does not jump.
      if old > (0.0 : Float) && measured != old && prefix < sc.scroll_offset {
        match ctrl {
          Some(c) => c.offset.set(c.offset.peek() + (measured - old))
          None => ()
        }
      }
      self.sliver_item_extents[idx] = measured
    }
    child.offset = sliver_point(prefix - sc.scroll_offset, (0.0 : Float), axis)
    prefix = prefix + e
    prefix_idx = idx + 1
  }
  let paint = @tmath.clamp_f(total - sc.scroll_offset, (0.0 : Float), sc.remaining_paint_extent)
  SliverGeometry::new(
    scroll_extent=total,
    paint_extent=paint,
    layout_extent=total,
    max_paint_extent=total,
    cache_extent=total,
    has_visual_overflow=total > sc.remaining_paint_extent,
  )
}

///|
/// A scrollable viewport composing multiple slivers (banner, pinned header, grid,
/// list) under one shared scroll position.
pub fn custom_scroll_view(
  key? : Key,
  controller? : ScrollController,
  axis? : Axis = Axis::Vertical,
  cache_extent? : Float = (250.0 : Float),
  slivers : Array[Widget],
) -> Widget {
  let ctrl = match controller {
    Some(c) => c
    None => ScrollController::new()
  }
  { key, kind: WidgetKind::CustomScrollViewNode(ctrl, axis, cache_extent, slivers) }
}

///|
/// Adapts a single box widget into a sliver.
pub fn sliver_to_box_adapter(key? : Key, child : Widget) -> Widget {
  { key, kind: WidgetKind::SliverToBoxAdapterNode(child) }
}

///|
/// Insets a sliver by the given padding.
pub fn sliver_padding(key? : Key, padding : EdgeInsets, sliver : Widget) -> Widget {
  { key, kind: WidgetKind::SliverPaddingNode(padding, sliver) }
}

///|
/// A virtualized sliver list with a fixed item extent.
pub fn sliver_fixed_extent_list(
  key? : Key,
  item_count~ : Int,
  item_extent~ : Float,
  controller : ScrollController,
  item_builder : (BuildContext, Int) -> Widget,
) -> Widget {
  { key, kind: WidgetKind::SliverFixedExtentListNode(item_count, item_extent, controller, item_builder) }
}

///|
/// A virtualized sliver list with variable item heights (estimated until measured).
pub fn sliver_list(
  key? : Key,
  item_count~ : Int,
  estimated_item_extent~ : Float,
  controller : ScrollController,
  item_builder : (BuildContext, Int) -> Widget,
) -> Widget {
  { key, kind: WidgetKind::SliverListNode(item_count, estimated_item_extent, controller, item_builder) }
}

///|
/// A virtualized sliver grid with a fixed cross-axis count.
pub fn sliver_grid(
  key? : Key,
  cross_count~ : Int,
  item_count~ : Int,
  main_extent~ : Float,
  controller : ScrollController,
  item_builder : (BuildContext, Int) -> Widget,
  main_spacing? : Float = (0.0 : Float),
  cross_spacing? : Float = (0.0 : Float),
) -> Widget {
  controller.item_count = item_count
  { key, kind: WidgetKind::SliverGridNode(cross_count, main_extent, main_spacing, cross_spacing, controller, item_builder) }
}

///|
/// A sliver header that can pin to the viewport top while scrolling.
pub fn sliver_persistent_header(
  key? : Key,
  pinned? : Bool = false,
  min_extent~ : Float,
  max_extent~ : Float,
  child : Widget,
) -> Widget {
  { key, kind: WidgetKind::SliverPersistentHeaderNode(pinned, min_extent, max_extent, child) }
}

///|
fn RenderNode::layout_sliver_grid(
  self : RenderNode,
  cross_count : Int,
  main_extent : Float,
  main_spacing : Float,
  cross_spacing : Float,
  count : Int,
  sc : SliverConstraints,
) -> SliverGeometry {
  let axis = sc.axis
  let cc = if cross_count > 0 { cross_count } else { 1 }
  let cell_cross = (sc.cross_axis_extent - cross_spacing * Float::from_int(cc - 1)) / Float::from_int(cc)
  let rows = (count + cc - 1) / cc
  let total = if rows > 0 {
    Float::from_int(rows) * main_extent + Float::from_int(rows - 1) * main_spacing
  } else {
    (0.0 : Float)
  }
  for i = 0; i < self.children.length(); i = i + 1 {
    let child = self.children[i]
    let idx = if i < self.list_indices.length() { self.list_indices[i] } else { i }
    let row = idx / cc
    let col = idx % cc
    let main_pos = Float::from_int(row) * (main_extent + main_spacing) - sc.scroll_offset
    let cross_pos = Float::from_int(col) * (cell_cross + cross_spacing)
    let _ = child.layout(sliver_box_constraints(cell_cross, Some(main_extent), axis))
    child.offset = sliver_point(main_pos, cross_pos, axis)
  }
  let paint = @tmath.clamp_f(total - sc.scroll_offset, (0.0 : Float), sc.remaining_paint_extent)
  SliverGeometry::new(
    scroll_extent=total,
    paint_extent=paint,
    layout_extent=total,
    max_paint_extent=total,
    cache_extent=total,
    has_visual_overflow=total > sc.remaining_paint_extent,
  )
}