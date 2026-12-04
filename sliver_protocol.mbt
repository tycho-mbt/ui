// M2 Flutter Sliver protocol: SliverConstraints / SliverGeometry and the physical
// parent data used to position sliver children inside a viewport.

///|
#derive(Eq, Debug)
pub(all) struct SliverConstraints {
  axis : Axis
  scroll_offset : Float
  preceding_scroll_extent : Float
  overlap : Float
  remaining_paint_extent : Float
  cross_axis_extent : Float
  viewport_main_axis_extent : Float
  cache_origin : Float
  remaining_cache_extent : Float
}

///|
pub fn SliverConstraints::new(
  axis? : Axis = Axis::Vertical,
  scroll_offset? : Float = (0.0 : Float),
  preceding_scroll_extent? : Float = (0.0 : Float),
  overlap? : Float = (0.0 : Float),
  remaining_paint_extent? : Float = (0.0 : Float),
  cross_axis_extent? : Float = (0.0 : Float),
  viewport_main_axis_extent? : Float = (0.0 : Float),
  cache_origin? : Float = (0.0 : Float),
  remaining_cache_extent? : Float = (0.0 : Float),
) -> SliverConstraints {
  {
    axis,
    scroll_offset,
    preceding_scroll_extent,
    overlap,
    remaining_paint_extent,
    cross_axis_extent,
    viewport_main_axis_extent,
    cache_origin,
    remaining_cache_extent,
  }
}

///|
#derive(Eq, Debug)
pub(all) struct SliverGeometry {
  scroll_extent : Float
  paint_extent : Float
  paint_origin : Float
  layout_extent : Float
  max_paint_extent : Float
  cache_extent : Float
  has_visual_overflow : Bool
}

///|
pub fn SliverGeometry::new(
  scroll_extent? : Float = (0.0 : Float),
  paint_extent? : Float = (0.0 : Float),
  paint_origin? : Float = (0.0 : Float),
  layout_extent? : Float = (0.0 : Float),
  max_paint_extent? : Float = (0.0 : Float),
  cache_extent? : Float = (0.0 : Float),
  has_visual_overflow? : Bool = false,
) -> SliverGeometry {
  {
    scroll_extent,
    paint_extent,
    paint_origin,
    layout_extent,
    max_paint_extent,
    cache_extent,
    has_visual_overflow,
  }
}

///|
pub fn SliverGeometry::zero() -> SliverGeometry {
  SliverGeometry::new()
}

///|
/// Physical positioning data computed by a sliver for each child box.
pub(all) struct SliverPhysicalParentData {
  mut paint_offset : @t2d.Point
  mut layout_offset : Float
}

///|
pub fn SliverPhysicalParentData::new() -> SliverPhysicalParentData {
  { paint_offset: @t2d.Point::zero(), layout_offset: (0.0 : Float) }
}