// M2 retained compositing layer tree: persistent CompositingLayer nodes with
// world-space bounds, TextureLayer (zero-copy GPU texture via Image2D::from_texture),
// LeaderLayer/FollowerLayer anchored through a shared LayerLink, ClipPathLayer,
// ShaderMaskLayer, ColorFilterLayer, and damage-rect computation for partial
// presentation. The legacy `Layer` enum bridges into this tree for compatibility.

///|
/// A shared anchor between a LeaderLayer and one or more FollowerLayers. The leader
/// writes its composited transform/size each frame; followers read it to stay
/// anchored (e.g. a tooltip tracking a button inside a scrolling viewport).
pub struct LayerLink {
  priv mut leader_transform : @t2d.Matrix3
  priv leader_size : @t2d.Size
  priv mut has_leader : Bool
}

///|
pub fn LayerLink::new() -> LayerLink {
  {
    leader_transform: @t2d.Matrix3::identity(),
    leader_size: @t2d.Size::zero(),
    has_leader: false,
  }
}

///|
pub fn LayerLink::leader_transform(self : LayerLink) -> @t2d.Matrix3 {
  self.leader_transform
}

///|
pub fn LayerLink::leader_size(self : LayerLink) -> @t2d.Size {
  self.leader_size
}

///|
/// Per-layer metadata: cached world-space bounds used for viewport culling and
/// damage-rect union.
pub(all) struct LayerMeta {
  mut world_bounds : @t2d.Rect
}

///|
pub fn LayerMeta::new() -> LayerMeta {
  { world_bounds: @t2d.Rect::new((0.0 : Float), (0.0 : Float), (0.0 : Float), (0.0 : Float)) }
}

///|
pub enum CompositingLayer {
  Container(LayerMeta, Array[CompositingLayer])
  Offset(LayerMeta, Float, Float, Array[CompositingLayer])
  Transform(LayerMeta, @t2d.Matrix3, Array[CompositingLayer])
  ClipRect(LayerMeta, @t2d.Rect, Array[CompositingLayer])
  ClipRRect(LayerMeta, @t2d.RRect, Array[CompositingLayer])
  ClipPath(LayerMeta, @t2d.Path, Array[CompositingLayer])
  Opacity(LayerMeta, Float, Array[CompositingLayer])
  ColorFilter(LayerMeta, @t2d.ColorFilter, Array[CompositingLayer])
  ShaderMask(LayerMeta, @t2d.Shader2D, @t2d.Rect, Array[CompositingLayer])
  BackdropFilter(LayerMeta, @t2d.Rect, @t2d.ImageFilter, Array[CompositingLayer])
  Leader(LayerMeta, LayerLink, Array[CompositingLayer])
  Follower(LayerMeta, LayerLink, @t2d.Point, Array[CompositingLayer])
  Picture(LayerMeta, @t2d.DisplayList)
  Texture(LayerMeta, @t2d.Image2D, @t2d.Rect, @t2d.Rect)
}

///|
fn meta_of(layer : CompositingLayer) -> LayerMeta {
  match layer {
    Container(m, _)
    | Offset(m, _, _, _)
    | Transform(m, _, _)
    | ClipRect(m, _, _)
    | ClipRRect(m, _, _)
    | ClipPath(m, _, _)
    | Opacity(m, _, _)
    | ColorFilter(m, _, _)
    | ShaderMask(m, _, _, _)
    | BackdropFilter(m, _, _, _)
    | Leader(m, _, _)
    | Follower(m, _, _, _)
    | Picture(m, _)
    | Texture(m, _, _, _) => m
  }
}

///|
fn emit_children(
  children : Array[CompositingLayer],
  canvas : @t2d.Canvas,
  xf : @t2d.Matrix3,
) -> Unit {
  for c in children {
    c.emit_with(canvas, xf)
  }
}

///|
/// Emit this layer subtree onto a canvas under the accumulated transform `xf`.
pub fn CompositingLayer::emit_with(
  self : CompositingLayer,
  canvas : @t2d.Canvas,
  xf : @t2d.Matrix3,
) -> Unit {
  match self {
    Container(_, children) => emit_children(children, canvas, xf)
    Offset(_, dx, dy, children) => {
      let _ = canvas.save()
      canvas.translate(dx, dy)
      emit_children(children, canvas, xf.concat(@t2d.Matrix3::translate(dx, dy)))
      canvas.restore()
    }
    Transform(_, mat, children) => {
      let _ = canvas.save()
      canvas.concat(mat)
      emit_children(children, canvas, xf.concat(mat))
      canvas.restore()
    }
    ClipRect(_, r, children) => {
      let _ = canvas.save()
      canvas.clip_rect(r)
      emit_children(children, canvas, xf)
      canvas.restore()
    }
    ClipRRect(_, rr, children) => {
      let _ = canvas.save()
      canvas.clip_rrect(rr)
      emit_children(children, canvas, xf)
      canvas.restore()
    }
    ClipPath(_, path, children) => {
      let _ = canvas.save()
      canvas.clip_path(path)
      emit_children(children, canvas, xf)
      canvas.restore()
    }
    Opacity(_, alpha, children) => {
      let _ = canvas.save_layer(
        paint=@t2d.Paint::fill(@t2d.Color::rgba((1.0 : Float), (1.0 : Float), (1.0 : Float), alpha)),
      )
      emit_children(children, canvas, xf)
      canvas.restore()
    }
    ColorFilter(_, cf, children) => {
      let _ = canvas.save_layer(paint=@t2d.Paint::new(color_filter=cf))
      emit_children(children, canvas, xf)
      canvas.restore()
    }
    ShaderMask(_, shader, bounds, children) => {
      let _ = canvas.save_layer(
        bounds~,
        paint=@t2d.Paint::new(shader=shader, blend_mode=@t2d.BlendMode2D::SrcIn),
      )
      emit_children(children, canvas, xf)
      canvas.restore()
    }
    BackdropFilter(_, bounds, filter, children) => {
      let _ = canvas.save_backdrop_layer(bounds, filter)
      emit_children(children, canvas, xf)
      canvas.restore()
    }
    Leader(_, link, children) => {
      // Publish the leader's composited transform for followers.
      link.leader_transform = xf
      link.has_leader = true
      emit_children(children, canvas, xf)
    }
    Follower(_, link, offset, children) => {
      let _ = canvas.save()
      // Apply the leader transform then the follower offset.
      canvas.concat(link.leader_transform)
      canvas.translate(offset.x, offset.y)
      emit_children(children, canvas, link.leader_transform.concat(@t2d.Matrix3::translate(offset.x, offset.y)))
      canvas.restore()
    }
    Picture(_, dl) => canvas.draw_display_list(dl)
    Texture(_, img, src, dst) => canvas.draw_image_rect(img, src, dst)
  }
}

///|
pub fn CompositingLayer::emit_to_canvas(self : CompositingLayer, canvas : @t2d.Canvas) -> Unit {
  self.emit_with(canvas, @t2d.Matrix3::identity())
}

///|
pub fn CompositingLayer::to_display_list(self : CompositingLayer) -> @t2d.DisplayList {
  let c = @t2d.Canvas::new()
  self.emit_to_canvas(c)
  c.finish()
}

///|
fn union_rect(a : @t2d.Rect, b : @t2d.Rect) -> @t2d.Rect {
  let x0 = @tmath.min_f(a.x, b.x)
  let y0 = @tmath.min_f(a.y, b.y)
  let x1 = @tmath.max_f(a.x + a.width, b.x + b.width)
  let y1 = @tmath.max_f(a.y + a.height, b.y + b.height)
  @t2d.Rect::new(x0, y0, x1 - x0, y1 - y0)
}

///|
/// Compute the union of picture/texture bounds (the damage region) under `xf`,
/// caching world bounds into each layer's metadata.
pub fn CompositingLayer::compute_damage(
  self : CompositingLayer,
  xf : @t2d.Matrix3,
) -> @t2d.Rect? {
  let m = meta_of(self)
  match self {
    Picture(_, dl) => {
      let b = dl.bounds()
      let wb = xf.map_rect(b)
      m.world_bounds = wb
      Some(wb)
    }
    Texture(_, _, _, dst) => {
      let wb = xf.map_rect(dst)
      m.world_bounds = wb
      Some(wb)
    }
    Offset(_, dx, dy, children) =>
      damage_children(children, xf.concat(@t2d.Matrix3::translate(dx, dy)), m)
    Transform(_, mat, children) => damage_children(children, xf.concat(mat), m)
    Leader(_, link, children) => {
      link.leader_transform = xf
      link.has_leader = true
      damage_children(children, xf, m)
    }
    Follower(_, link, offset, children) =>
      damage_children(children, link.leader_transform.concat(@t2d.Matrix3::translate(offset.x, offset.y)), m)
    Container(_, children)
    | ClipRect(_, _, children)
    | ClipRRect(_, _, children)
    | ClipPath(_, _, children)
    | Opacity(_, _, children)
    | ColorFilter(_, _, children)
    | ShaderMask(_, _, _, children)
    | BackdropFilter(_, _, _, children) => damage_children(children, xf, m)
  }
}

///|
fn damage_children(
  children : Array[CompositingLayer],
  xf : @t2d.Matrix3,
  m : LayerMeta,
) -> @t2d.Rect? {
  let mut acc : @t2d.Rect? = None
  for c in children {
    match c.compute_damage(xf) {
      Some(r) =>
        acc = match acc {
          Some(prev) => Some(union_rect(prev, r))
          None => Some(r)
        }
      None => ()
    }
  }
  match acc {
    Some(r) => m.world_bounds = r
    None => ()
  }
  acc
}

///|
/// Bridge the legacy temporary `Layer` enum into a retained CompositingLayer tree.
pub fn Layer::to_compositing(self : Layer) -> CompositingLayer {
  let kids = fn(arr : Array[Layer]) -> Array[CompositingLayer] {
    let out : Array[CompositingLayer] = []
    for l in arr {
      out.push(l.to_compositing())
    }
    out
  }
  match self {
    Layer::Container(children) => CompositingLayer::Container(LayerMeta::new(), kids(children))
    Layer::Offset(dx, dy, children) =>
      CompositingLayer::Offset(LayerMeta::new(), dx, dy, kids(children))
    Layer::Transform(mat, children) =>
      CompositingLayer::Transform(LayerMeta::new(), mat, kids(children))
    Layer::ClipRect(r, children) =>
      CompositingLayer::ClipRect(LayerMeta::new(), r, kids(children))
    Layer::ClipRRect(rr, children) =>
      CompositingLayer::ClipRRect(LayerMeta::new(), rr, kids(children))
    Layer::ClipPath(path, children) =>
      CompositingLayer::ClipPath(LayerMeta::new(), path, kids(children))
    Layer::Opacity(a, children) =>
      CompositingLayer::Opacity(LayerMeta::new(), a, kids(children))
    Layer::ColorFilter(cf, children) =>
      CompositingLayer::ColorFilter(LayerMeta::new(), cf, kids(children))
    Layer::ShaderMask(shader, bounds, children) =>
      CompositingLayer::ShaderMask(LayerMeta::new(), shader, bounds, kids(children))
    Layer::BackdropFilter(r, f, children) =>
      CompositingLayer::BackdropFilter(LayerMeta::new(), r, f, kids(children))
    Layer::Leader(link, children) =>
      CompositingLayer::Leader(LayerMeta::new(), link, kids(children))
    Layer::Follower(link, offset, children) =>
      CompositingLayer::Follower(LayerMeta::new(), link, offset, kids(children))
    Layer::Picture(dl) => CompositingLayer::Picture(LayerMeta::new(), dl)
    Layer::Texture(img, src, dst) => CompositingLayer::Texture(LayerMeta::new(), img, src, dst)
  }
}

///|
/// Zero-copy embed of an external GPU texture (e.g. a tycho_3d / tycho_nurbs
/// offscreen viewport) into the UI tree via Image2D::from_texture.
pub fn texture_view(
  key? : Key,
  texture : @rhi.Texture,
  width : Float,
  height : Float,
) -> Widget {
  let img = @t2d.Image2D::from_texture(texture)
  let src = @t2d.Rect::new(
    (0.0 : Float),
    (0.0 : Float),
    Float::from_int(img.width),
    Float::from_int(img.height),
  )
  let dst = @t2d.Rect::new((0.0 : Float), (0.0 : Float), width, height)
  { key, kind: WidgetKind::TextureViewNode(img, src, dst) }
}

///|
/// Publishes its composited transform into `link` so FollowerLayers stay anchored.
pub fn leader_layer(key? : Key, link : LayerLink, child : Widget) -> Widget {
  { key, kind: WidgetKind::LeaderLayerNode(link, child) }
}

///|
/// Anchors its child to a LeaderLayer through `link`, with an optional offset.
pub fn follower_layer(
  key? : Key,
  link : LayerLink,
  offset? : @t2d.Point = @t2d.Point::zero(),
  child : Widget,
) -> Widget {
  { key, kind: WidgetKind::FollowerLayerNode(link, offset, child) }
}