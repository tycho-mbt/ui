// Compositing Layer tree (Offset, Transform, Clip, Opacity, BackdropFilter, Picture)
// flattening into a single tycho_2d::DisplayList.

///|
pub enum Layer {
  Container(Array[Layer])
  Offset(Float, Float, Array[Layer])
  Transform(@t2d.Matrix3, Array[Layer])
  ClipRect(@t2d.Rect, Array[Layer])
  ClipRRect(@t2d.RRect, Array[Layer])
  ClipPath(@t2d.Path, Array[Layer])
  Opacity(Float, Array[Layer])
  ColorFilter(@t2d.ColorFilter, Array[Layer])
  ShaderMask(@t2d.Shader2D, @t2d.Rect, Array[Layer])
  BackdropFilter(@t2d.Rect, @t2d.ImageFilter, Array[Layer])
  Leader(LayerLink, Array[Layer])
  Follower(LayerLink, @t2d.Point, Array[Layer])
  Picture(@t2d.DisplayList)
  Texture(@t2d.Image2D, @t2d.Rect, @t2d.Rect)
}

///|
pub fn Layer::emit_to_canvas(self : Layer, canvas : @t2d.Canvas) -> Unit {
  // Delegate to the retained compositing tree (M2), which handles transform
  // accumulation, Leader/Follower anchoring, texture blits and damage bounds.
  self.to_compositing().emit_to_canvas(canvas)
}

///|
pub fn Layer::to_display_list(self : Layer) -> @t2d.DisplayList {
  let c = @t2d.Canvas::new()
  self.emit_to_canvas(c)
  c.finish()
}
