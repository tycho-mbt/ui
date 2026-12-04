// M2 advanced box layout widgets: AspectRatio, FittedBox, FractionallySizedBox,
// IntrinsicWidth/Height, Offstage and LayoutBuilder. These build on the intrinsic
// sizing protocol (render_box_protocol.mbt) and the built-in RenderNode fast path.

///|
/// Forces its child to a width/height ratio, sizing itself to the incoming
/// constraints (width-driven when bounded, otherwise height-driven).
pub fn aspect_ratio(
  key? : Key,
  ratio : Float,
  child : Widget,
) -> Widget {
  { key, kind: WidgetKind::AspectRatioNode(ratio, child) }
}

///|
/// Scales and positions its child to fit inside its own bounds according to `fit`.
pub fn fitted_box(
  key? : Key,
  fit? : BoxFit = BoxFit::Contain,
  alignment? : Alignment = Alignment::center(),
  child : Widget,
) -> Widget {
  { key, kind: WidgetKind::FittedBoxNode(fit, alignment, child) }
}

///|
/// Sizes its child to a fraction of its own bounds, aligning it within.
pub fn fractionally_sized_box(
  key? : Key,
  width_factor? : Float,
  height_factor? : Float,
  alignment? : Alignment = Alignment::center(),
  child : Widget,
) -> Widget {
  { key, kind: WidgetKind::FractionallySizedBoxNode(width_factor, height_factor, alignment, child) }
}

///|
/// Sizes its child to the child's maximum intrinsic width.
pub fn intrinsic_width(key? : Key, child : Widget) -> Widget {
  { key, kind: WidgetKind::IntrinsicWidthNode(child) }
}

///|
/// Sizes its child to the child's maximum intrinsic height.
pub fn intrinsic_height(key? : Key, child : Widget) -> Widget {
  { key, kind: WidgetKind::IntrinsicHeightNode(child) }
}

///|
/// Hides its child (zero size, no paint/hit) when `offstage` is true.
pub fn offstage(
  key? : Key,
  offstage? : Bool = true,
  child : Widget,
) -> Widget {
  { key, kind: WidgetKind::OffstageNode(offstage, child) }
}

///|
/// Builds its child responsively from the actual layout constraints. The render
/// node publishes incoming constraints each layout; the element rebuilds on the
/// next frame when they change (e.g. single column < 600px vs sidebar + main).
pub fn layout_builder(
  key? : Key,
  builder : (BuildContext, BoxConstraints) -> Widget,
) -> Widget {
  let signal = Signal::new(BoxConstraints::tight(@t2d.Size::zero()))
  { key, kind: WidgetKind::LayoutBuilderNode(signal, builder) }
}

///|
/// A handle letting a CustomMultiChildLayout delegate lay out and position its
/// children by index (id).
pub struct MultiChildLayoutHelper {
  priv nodes : Array[RenderNode]
}

///|
pub fn MultiChildLayoutHelper::count(self : MultiChildLayoutHelper) -> Int {
  self.nodes.length()
}

///|
pub fn MultiChildLayoutHelper::layout_child(
  self : MultiChildLayoutHelper,
  id : Int,
  constraints : BoxConstraints,
) -> @t2d.Size {
  self.nodes[id].layout(constraints)
}

///|
pub fn MultiChildLayoutHelper::position_child(
  self : MultiChildLayoutHelper,
  id : Int,
  offset : @t2d.Point,
) -> Unit {
  self.nodes[id].offset = offset
}

///|
pub fn MultiChildLayoutHelper::size_of(
  self : MultiChildLayoutHelper,
  id : Int,
) -> @t2d.Size {
  self.nodes[id].size
}

///|
pub fn MultiChildLayoutHelper::has_child(
  self : MultiChildLayoutHelper,
  id : Int,
) -> Bool {
  id >= 0 && id < self.nodes.length()
}

///|
/// A multi-child layout driven by a delegate that sizes and positions each child
/// explicitly (Flutter CustomMultiChildLayout).
pub fn custom_multi_child_layout(
  key? : Key,
  delegate : (BoxConstraints, MultiChildLayoutHelper) -> @t2d.Size,
  children : Array[Widget],
) -> Widget {
  { key, kind: WidgetKind::CustomMultiChildLayoutNode(delegate, children) }
}