// Open RenderObject protocol (M1). Custom layout/paint/hit-test nodes implement
// `RenderObject` and are bridged into the built-in RenderNode tree through
// `RenderKind::Custom`, so they participate in the same single-pass layout,
// layer emission and reverse-order hit-test as the built-in fast path.
//
// `RenderChildren` exposes the element-managed child RenderNodes to a custom
// render object without leaking the private RenderNode internals. This is the
// base onto which M2 adds RelayoutBoundary and the Sliver protocol.

///|
/// A handle to the child render nodes owned by a custom render object's element.
pub struct RenderChildren {
  priv nodes : Array[RenderNode]
}

///|
pub fn RenderChildren::count(self : RenderChildren) -> Int {
  self.nodes.length()
}

///|
pub fn RenderChildren::layout_child(
  self : RenderChildren,
  index : Int,
  constraints : BoxConstraints,
) -> @t2d.Size {
  self.nodes[index].layout(constraints)
}

///|
pub fn RenderChildren::size_of(self : RenderChildren, index : Int) -> @t2d.Size {
  self.nodes[index].size
}

///|
pub fn RenderChildren::offset_of(
  self : RenderChildren,
  index : Int,
) -> @t2d.Point {
  self.nodes[index].offset
}

///|
pub fn RenderChildren::set_offset(
  self : RenderChildren,
  index : Int,
  offset : @t2d.Point,
) -> Unit {
  self.nodes[index].offset = offset
}

///|
/// Paint a child at its current offset onto `canvas`.
pub fn RenderChildren::paint_child(
  self : RenderChildren,
  index : Int,
  canvas : @t2d.Canvas,
) -> Unit {
  let ch = self.nodes[index]
  let layer = ch.build_layer()
  let off = ch.offset
  if off.x != (0.0 : Float) || off.y != (0.0 : Float) {
    let _ = canvas.save()
    canvas.translate(off.x, off.y)
    layer.emit_to_canvas(canvas)
    canvas.restore()
  } else {
    layer.emit_to_canvas(canvas)
  }
}

///|
pub fn RenderChildren::hit_test_child(
  self : RenderChildren,
  index : Int,
  local_pos : @t2d.Point,
  out : Array[HitTestEntry],
) -> Bool {
  let ch = self.nodes[index]
  ch.hit_test(local_pos.sub(ch.offset), out)
}

///|
/// Open render protocol. `perform_layout` sizes the node and positions children;
/// `paint` draws the node (children via `RenderChildren`); `hit_test` reports
/// hits in reverse paint order. Default free helpers below cover the common
/// single-child passthrough case.
pub trait RenderObject {
  perform_layout(Self, BoxConstraints, RenderChildren) -> @t2d.Size
  paint(Self, @t2d.Canvas, RenderChildren) -> Unit
  hit_test(Self, @t2d.Point, Array[HitTestEntry], RenderChildren) -> Bool
}

///|
/// A minimal single-child render box base: lays the child out under the incoming
/// constraints, paints it, and forwards hit-tests. Custom boxes can wrap this or
/// implement `RenderObject` directly for full control.
pub struct RenderBox {
  priv mut size : @t2d.Size
}

///|
pub fn RenderBox::new() -> RenderBox {
  { size: @t2d.Size::zero() }
}

///|
impl RenderObject for RenderBox with perform_layout(self, constraints, children) {
  let sz = if children.count() > 0 {
    let csz = children.layout_child(0, constraints)
    children.set_offset(0, @t2d.Point::zero())
    csz
  } else {
    constraints.constrain(@t2d.Size::zero())
  }
  self.size = sz
  sz
}

///|
impl RenderObject for RenderBox with paint(_self, canvas, children) {
  for i = 0; i < children.count(); i = i + 1 {
    children.paint_child(i, canvas)
  }
}

///|
impl RenderObject for RenderBox with hit_test(_self, pos, out, children) {
  let mut hit = false
  let mut i = children.count() - 1
  while i >= 0 {
    if children.hit_test_child(i, pos, out) {
      hit = true
    }
    i = i - 1
  }
  hit
}