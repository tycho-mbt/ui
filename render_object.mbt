// RenderObject tree: single-pass BoxConstraints layout, RepaintBoundary DisplayList caching,
// Layer emission, and reverse-paint-order HitTest.

///|
priv enum RenderKind {
  Box(Float?, Float?)
  Padding(EdgeInsets)
  Align(Alignment)
  Constrained(BoxConstraints)
  Decorated(DecoratedProps)
  Flex(Axis, MainAxisAlignment, CrossAxisAlignment, MainAxisSize, Float)
  FlexChild(Int, FlexFit)
  Stack(Alignment)
  Positioned(Float?, Float?, Float?, Float?, Float?, Float?)
  Wrap(Float, Float)
  ClipRect
  ClipRRect(Float)
  Opacity(Float)
  Transform(@t2d.Matrix3)
  BackdropFilter(Float, Float, @t2d.Color)
  RepaintBoundary
  Text(String, @t2d.TextStyle, @t2d.TextAlign, Int, String)
  Image(@t2d.Image2D, Float, Float)
  CustomPaint(@t2d.Size, (@t2d.Canvas, @t2d.Size) -> Unit)
  Gesture(GestureCallbacks)
  ListView(Int, Float, ScrollController)
  ScrollViewport(ScrollController, Axis)
  TextField(TextController, String, Float, Float, ThemeData)
  // M2 advanced box layout primitives.
  AspectRatio(Float)
  FittedBox(BoxFit, Alignment)
  FractionallySizedBox(Float?, Float?, Alignment)
  IntrinsicWidth
  IntrinsicHeight
  Offstage(Bool)
  LayoutBuilder(Signal[BoxConstraints])
  CustomMultiChildLayout((BoxConstraints, MultiChildLayoutHelper) -> @t2d.Size)
  // M2 Sliver scrolling engine.
  SliverViewport(ScrollController, Axis, Float)
  SliverToBoxAdapter
  SliverPadding(EdgeInsets)
  SliverFixedExtentList(Int, Float, ScrollController)
  SliverList(Int, Float, ScrollController)
  SliverGrid(Int, Float, Float, Float, ScrollController)
  SliverPersistentHeader(Bool, Float, Float)
  // M2 Qt-style desktop layout.
  GridLayout(Array[TrackSize], Array[TrackSize], Float, Float, Array[GridPlacement])
  SplitView(Axis, SplitController, Array[Float], Float)
  // M2 retained compositing layer widgets.
  TextureLayer(@t2d.Image2D, @t2d.Rect, @t2d.Rect)
  LeaderLayer(LayerLink)
  FollowerLayer(LayerLink, @t2d.Point)
  // Open extension point: a user-defined render object (see render_core.mbt).
  Custom(&RenderObject)
}

///|
pub struct RenderNode {
  priv id : Int
  priv mut kind : RenderKind
  priv mut size : @t2d.Size
  priv mut offset : @t2d.Point
  priv mut last_constraints : BoxConstraints?
  priv mut needs_layout : Bool
  priv mut needs_paint : Bool
  priv is_repaint_boundary : Bool
  priv mut cached_dl : @t2d.DisplayList?
  priv children : Array[RenderNode]
  priv mut text_para : @t2d.Paragraph?
  // ListView active item metadata: (index -> child index in children)
  priv list_indices : Array[Int]
  // M2 variable-height SliverList measured extents (0 = unmeasured -> estimate).
  priv sliver_item_extents : Array[Float]
  // M2 incremental pipeline: parent chain, depth and relayout boundary.
  priv mut parent : RenderNode?
  priv mut depth : Int
  priv mut relayout_boundary : RenderNode?
  priv mut parent_uses_size : Bool
  priv mut sized_by_parent : Bool
  priv mut layout_count : Int
  // M2 RepaintBoundary offscreen-cache promotion: consecutive stable frames and
  // the promoted GPU texture image (blit instead of re-recording the DisplayList).
  priv mut stable_frames : Int
  priv mut promoted_image : @t2d.Image2D?
}

///|
fn RenderNode::new(id : Int, kind : RenderKind) -> RenderNode {
  let is_rb = match kind {
    RenderKind::RepaintBoundary | RenderKind::ListView(_, _, _) => true
    _ => false
  }
  {
    id,
    kind,
    size: @t2d.Size::zero(),
    offset: @t2d.Point::zero(),
    last_constraints: None,
    needs_layout: true,
    needs_paint: true,
    is_repaint_boundary: is_rb,
    cached_dl: None,
    children: [],
    text_para: None,
    list_indices: [],
    sliver_item_extents: [],
    parent: None,
    depth: 0,
    relayout_boundary: None,
    parent_uses_size: true,
    sized_by_parent: false,
    layout_count: 0,
    stable_frames: 0,
    promoted_image: None,
  }
}

///|
fn compute_main_offsets(
  align : MainAxisAlignment,
  free_space : Float,
  gap : Float,
  count : Int,
) -> (Float, Float) {
  if count <= 0 {
    return ((0.0 : Float), gap)
  }
  let f = @tmath.max_f((0.0 : Float), free_space)
  match align {
    MainAxisAlignment::Start => ((0.0 : Float), gap)
    MainAxisAlignment::End => (f, gap)
    MainAxisAlignment::Center => (f * (0.5 : Float), gap)
    MainAxisAlignment::SpaceBetween =>
      if count > 1 {
        ((0.0 : Float), gap + f / Float::from_int(count - 1))
      } else {
        ((0.0 : Float), gap)
      }
    MainAxisAlignment::SpaceAround => {
      let step = f / Float::from_int(count)
      (step * (0.5 : Float), gap + step)
    }
    MainAxisAlignment::SpaceEvenly => {
      let step = f / Float::from_int(count + 1)
      (step, gap + step)
    }
  }
}

///|
pub fn RenderNode::layout(self : RenderNode, constraints : BoxConstraints) -> @t2d.Size {
  self.layout_with(constraints, true)
}

///|
fn RenderNode::layout_with(
  self : RenderNode,
  constraints : BoxConstraints,
  parent_uses_size : Bool,
) -> @t2d.Size {
  if !self.needs_layout && self.last_constraints == Some(constraints) {
    return self.size
  }
  self.layout_count = self.layout_count + 1
  // Relayout boundary determination (Flutter rendering/object.dart): a node is
  // its own boundary when the parent does not use its size, it is sized purely
  // by constraints, the constraints are tight, or it is the root.
  self.parent_uses_size = parent_uses_size
  self.sized_by_parent = kind_sized_by_parent(self.kind)
  let is_boundary = !parent_uses_size ||
    self.sized_by_parent ||
    constraints.is_tight() ||
    self.parent is None
  self.relayout_boundary = if is_boundary {
    Some(self)
  } else {
    match self.parent {
      Some(p) => p.relayout_boundary
      None => Some(self)
    }
  }
  self.last_constraints = Some(constraints)
  self.needs_layout = false
  self.needs_paint = true
  self.cached_dl = None

  let sz = match self.kind {
    RenderKind::Box(wo, ho) => {
      let cw = match wo {
        Some(w) => w
        None => if constraints.has_bounded_width() { constraints.max_width } else { (0.0 : Float) }
      }
      let ch = match ho {
        Some(h) => h
        None => if constraints.has_bounded_height() { constraints.max_height } else { (0.0 : Float) }
      }
      if self.children.length() == 0 {
        constraints.constrain(
          @t2d.Size::new(
            match wo { Some(w) => w; None => (0.0 : Float) },
            match ho { Some(h) => h; None => (0.0 : Float) },
          ),
        )
      } else {
        let child_c = BoxConstraints::new(
          min_width=match wo { Some(w) => @tmath.clamp_f(w, constraints.min_width, constraints.max_width); None => constraints.min_width },
          max_width=match wo { Some(w) => @tmath.clamp_f(w, constraints.min_width, constraints.max_width); None => constraints.max_width },
          min_height=match ho { Some(h) => @tmath.clamp_f(h, constraints.min_height, constraints.max_height); None => constraints.min_height },
          max_height=match ho { Some(h) => @tmath.clamp_f(h, constraints.min_height, constraints.max_height); None => constraints.max_height },
        )
        let csz = self.children[0].layout(child_c)
        self.children[0].offset = @t2d.Point::zero()
        let _ = (cw, ch)
        constraints.constrain(csz)
      }
    }
    RenderKind::Padding(insets) => {
      if self.children.length() == 0 {
        constraints.constrain(@t2d.Size::new(insets.horizontal(), insets.vertical()))
      } else {
        let inner_c = constraints.deflate(insets)
        let csz = self.children[0].layout(inner_c)
        self.children[0].offset = @t2d.Point::new(insets.left, insets.top)
        constraints.constrain(
          @t2d.Size::new(csz.width + insets.horizontal(), csz.height + insets.vertical()),
        )
      }
    }
    RenderKind::Align(al) => {
      if self.children.length() == 0 {
        constraints.constrain(@t2d.Size::zero())
      } else {
        let csz = self.children[0].layout(constraints.loosen())
        let self_sz = constraints.constrain(
          @t2d.Size::new(
            if constraints.has_bounded_width() { constraints.max_width } else { csz.width },
            if constraints.has_bounded_height() { constraints.max_height } else { csz.height },
          ),
        )
        self.children[0].offset = al.along_offset(self_sz, csz)
        self_sz
      }
    }
    RenderKind::Constrained(extra) => {
      let merged = extra.enforce(constraints)
      if self.children.length() == 0 {
        merged.constrain(@t2d.Size::zero())
      } else {
        let csz = self.children[0].layout(merged)
        self.children[0].offset = @t2d.Point::zero()
        csz
      }
    }
    RenderKind::Decorated(_)
    | RenderKind::ClipRect
    | RenderKind::ClipRRect(_)
    | RenderKind::Opacity(_)
    | RenderKind::Transform(_)
    | RenderKind::BackdropFilter(_, _, _)
    | RenderKind::RepaintBoundary
    | RenderKind::Gesture(_)
    | RenderKind::FlexChild(_, _)
    | RenderKind::Positioned(_, _, _, _, _, _) =>
      if self.children.length() == 0 {
        constraints.constrain(@t2d.Size::zero())
      } else {
        let csz = self.children[0].layout(constraints)
        self.children[0].offset = @t2d.Point::zero()
        csz
      }
    RenderKind::Flex(axis, main_align, cross_align, main_size, gap) => {
      let is_horiz = axis == Axis::Horizontal
      let n = self.children.length()
      let max_main = if is_horiz { constraints.max_width } else { constraints.max_height }
      let max_cross = if is_horiz { constraints.max_height } else { constraints.max_width }
      let min_cross = if is_horiz { constraints.min_height } else { constraints.min_width }
      let total_gap = if n > 1 { gap * Float::from_int(n - 1) } else { (0.0 : Float) }

      let mut total_flex = 0
      let mut fixed_main = total_gap
      let mut max_child_cross = min_cross

      let child_cross_min = if cross_align == CrossAxisAlignment::Stretch && max_cross < INF * (0.5 : Float) {
        max_cross
      } else {
        (0.0 : Float)
      }

      // Pass 1: layout non-flex children with unbounded main axis
      for ch in self.children {
        match ch.kind {
          RenderKind::FlexChild(fl, _) => total_flex = total_flex + fl
          _ => {
            let cc = if is_horiz {
              BoxConstraints::new(min_height=child_cross_min, max_height=max_cross)
            } else {
              BoxConstraints::new(min_width=child_cross_min, max_width=max_cross)
            }
            let csz = ch.layout(cc)
            let cm = if is_horiz { csz.width } else { csz.height }
            let cx = if is_horiz { csz.height } else { csz.width }
            fixed_main = fixed_main + cm
            if cx > max_child_cross { max_child_cross = cx }
          }
        }
      }

      // Pass 2: distribute remaining space among flex children
      let has_bound_main = max_main < INF * (0.5 : Float)
      let avail_for_flex = if has_bound_main {
        @tmath.max_f((0.0 : Float), max_main - fixed_main)
      } else {
        (0.0 : Float)
      }
      let mut used_main = fixed_main
      for ch in self.children {
        match ch.kind {
          RenderKind::FlexChild(fl, fit) => {
            let alloc = if total_flex > 0 && has_bound_main {
              avail_for_flex * Float::from_int(fl) / Float::from_int(total_flex)
            } else {
              (0.0 : Float)
            }
            let min_m = if fit == FlexFit::Tight { alloc } else { (0.0 : Float) }
            let max_m = if has_bound_main { alloc } else { INF }
            let cc = if is_horiz {
              BoxConstraints::new(
                min_width=min_m,
                max_width=max_m,
                min_height=child_cross_min,
                max_height=max_cross,
              )
            } else {
              BoxConstraints::new(
                min_width=child_cross_min,
                max_width=max_cross,
                min_height=min_m,
                max_height=max_m,
              )
            }
            let csz = ch.layout(cc)
            let cm = if is_horiz { csz.width } else { csz.height }
            let cx = if is_horiz { csz.height } else { csz.width }
            used_main = used_main + cm
            if cx > max_child_cross { max_child_cross = cx }
          }
          _ => ()
        }
      }

      let final_main = if main_size == MainAxisSize::Max && has_bound_main {
        @tmath.max_f(used_main, max_main)
      } else {
        used_main
      }
      let self_sz = constraints.constrain(
        if is_horiz {
          @t2d.Size::new(final_main, max_child_cross)
        } else {
          @t2d.Size::new(max_child_cross, final_main)
        },
      )
      let real_main = if is_horiz { self_sz.width } else { self_sz.height }
      let real_cross = if is_horiz { self_sz.height } else { self_sz.width }
      let free_space = real_main - used_main
      let (start_off, step_gap) = compute_main_offsets(main_align, free_space, gap, n)
      // Baseline alignment (horizontal flex): align children on their first text
      // baseline by offsetting each by (max_baseline - child_baseline).
      let mut max_baseline = (0.0 : Float)
      if cross_align == CrossAxisAlignment::Baseline && is_horiz {
        for ch in self.children {
          match ch.compute_baseline(TextBaseline::Alphabetic) {
            Some(b) => if b > max_baseline { max_baseline = b }
            None => ()
          }
        }
      }
      let mut cursor = start_off
      for ch in self.children {
        let cm = if is_horiz { ch.size.width } else { ch.size.height }
        let cx = if is_horiz { ch.size.height } else { ch.size.width }
        let cross_off = match cross_align {
          CrossAxisAlignment::Start | CrossAxisAlignment::Stretch => (0.0 : Float)
          CrossAxisAlignment::Center => (real_cross - cx) * (0.5 : Float)
          CrossAxisAlignment::End => real_cross - cx
          CrossAxisAlignment::Baseline =>
            if is_horiz {
              match ch.compute_baseline(TextBaseline::Alphabetic) {
                Some(b) => max_baseline - b
                None => (0.0 : Float)
              }
            } else {
              (0.0 : Float)
            }
        }
        ch.offset = if is_horiz {
          @t2d.Point::new(cursor, cross_off)
        } else {
          @t2d.Point::new(cross_off, cursor)
        }
        cursor = cursor + cm + step_gap
      }
      self_sz
    }
    RenderKind::Stack(al) => {
      let mut max_w = constraints.min_width
      let mut max_h = constraints.min_height
      let loose = constraints.loosen()
      for ch in self.children {
        match ch.kind {
          RenderKind::Positioned(_, _, _, _, wo, ho) => {
            let pc = BoxConstraints::new(
              min_width=match wo { Some(w) => w; None => (0.0 : Float) },
              max_width=match wo { Some(w) => w; None => loose.max_width },
              min_height=match ho { Some(h) => h; None => (0.0 : Float) },
              max_height=match ho { Some(h) => h; None => loose.max_height },
            )
            let _ = ch.layout(pc)
          }
          _ => {
            let csz = ch.layout(loose)
            if csz.width > max_w { max_w = csz.width }
            if csz.height > max_h { max_h = csz.height }
          }
        }
      }
      let self_sz = constraints.constrain(
        @t2d.Size::new(
          if constraints.has_bounded_width() { @tmath.max_f(max_w, constraints.max_width) } else { max_w },
          if constraints.has_bounded_height() { @tmath.max_f(max_h, constraints.max_height) } else { max_h },
        ),
      )
      for ch in self.children {
        match ch.kind {
          RenderKind::Positioned(lo, to, ro, bo, wo, ho) => {
            let pw = match (lo, ro, wo) {
              (Some(l), Some(r), None) => Some(@tmath.max_f((0.0 : Float), self_sz.width - l - r))
              _ => wo
            }
            let ph = match (to, bo, ho) {
              (Some(t), Some(b), None) => Some(@tmath.max_f((0.0 : Float), self_sz.height - t - b))
              _ => ho
            }
            if pw is Some(_) || ph is Some(_) {
              let pc = BoxConstraints::new(
                min_width=match pw { Some(w) => w; None => (0.0 : Float) },
                max_width=match pw { Some(w) => w; None => self_sz.width },
                min_height=match ph { Some(h) => h; None => (0.0 : Float) },
                max_height=match ph { Some(h) => h; None => self_sz.height },
              )
              let _ = ch.layout(pc)
            }
            let x = match (lo, ro) {
              (Some(l), _) => l
              (None, Some(r)) => self_sz.width - ch.size.width - r
              (None, None) => (0.0 : Float)
            }
            let y = match (to, bo) {
              (Some(t), _) => t
              (None, Some(b)) => self_sz.height - ch.size.height - b
              (None, None) => (0.0 : Float)
            }
            ch.offset = @t2d.Point::new(x, y)
          }
          _ => ch.offset = al.along_offset(self_sz, ch.size)
        }
      }
      self_sz
    }
    RenderKind::Wrap(spacing, run_spacing) => {
      let max_w = if constraints.has_bounded_width() {
        constraints.max_width
      } else {
        (1.0e6 : Float)
      }
      let loose = BoxConstraints::new(max_width=max_w, max_height=constraints.max_height)
      let mut x = (0.0 : Float)
      let mut y = (0.0 : Float)
      let mut row_h = (0.0 : Float)
      let mut max_used_w = (0.0 : Float)
      for ch in self.children {
        let csz = ch.layout(loose)
        if x > (0.0 : Float) && x + csz.width > max_w {
          x = (0.0 : Float)
          y = y + row_h + run_spacing
          row_h = (0.0 : Float)
        }
        ch.offset = @t2d.Point::new(x, y)
        x = x + csz.width + spacing
        if csz.height > row_h { row_h = csz.height }
        let line_right = x - spacing
        if line_right > max_used_w { max_used_w = line_right }
      }
      constraints.constrain(@t2d.Size::new(max_used_w, y + row_h))
    }
    RenderKind::Text(content, style, align, max_lines, ellipsis) => {
      let para = @t2d.ParagraphBuilder::new(
        style=@t2d.ParagraphStyle::new(align~, max_lines~, ellipsis~),
      )
        .add_text(content, style~)
        .build()
      let max_w = if constraints.has_bounded_width() {
        constraints.max_width
      } else {
        (1.0e9 : Float)
      }
      para.layout(max_w)
      self.text_para = Some(para)
      constraints.constrain(@t2d.Size::new(para.width(), para.height()))
    }
    RenderKind::Image(_, w, h) => constraints.constrain(@t2d.Size::new(w, h))
    RenderKind::CustomPaint(pref, _) => constraints.constrain(pref)
    RenderKind::ListView(count, item_extent, ctrl) => {
      let vw = if constraints.has_bounded_width() {
        constraints.max_width
      } else {
        (400.0 : Float)
      }
      let vh = if constraints.has_bounded_height() {
        constraints.max_height
      } else {
        (360.0 : Float)
      }
      let total_h = Float::from_int(count) * item_extent
      ctrl.viewport_extent = vh
      ctrl.max_extent = @tmath.max_f((0.0 : Float), total_h - vh)
      let scroll_y = @tmath.clamp_f(ctrl.offset.peek(), (0.0 : Float), ctrl.max_extent)
      for i = 0; i < self.children.length(); i = i + 1 {
        let ch = self.children[i]
        let item_idx = if i < self.list_indices.length() {
          self.list_indices[i]
        } else {
          i
        }
        let _ = ch.layout(
          BoxConstraints::new(
            min_width=vw,
            max_width=vw,
            min_height=item_extent,
            max_height=item_extent,
          ),
        )
        ch.offset = @t2d.Point::new(
          (0.0 : Float),
          Float::from_int(item_idx) * item_extent - scroll_y,
        )
      }
      constraints.constrain(@t2d.Size::new(vw, vh))
    }
    RenderKind::ScrollViewport(ctrl, axis) => {
      let vw = if constraints.has_bounded_width() {
        constraints.max_width
      } else {
        (400.0 : Float)
      }
      let vh = if constraints.has_bounded_height() {
        constraints.max_height
      } else {
        (400.0 : Float)
      }
      let child_bc = match axis {
        Axis::Vertical =>
          BoxConstraints::new(
            min_width=constraints.min_width,
            max_width=vw,
            max_height=(1.0e9 : Float),
          )
        Axis::Horizontal =>
          BoxConstraints::new(
            min_height=constraints.min_height,
            max_width=(1.0e9 : Float),
            max_height=vh,
          )
      }
      let mut cw = (0.0 : Float)
      let mut ch = (0.0 : Float)
      if self.children.length() > 0 {
        let csz = self.children[0].layout(child_bc)
        cw = csz.width
        ch = csz.height
      }
      let sz = constraints.constrain(@t2d.Size::new(@tmath.min_f(vw, cw), @tmath.min_f(vh, ch)))
      let vp_ext = match axis {
        Axis::Vertical => sz.height
        Axis::Horizontal => sz.width
      }
      let content_ext = match axis {
        Axis::Vertical => ch
        Axis::Horizontal => cw
      }
      ctrl.viewport_extent = vp_ext
      ctrl.max_extent = @tmath.max_f((0.0 : Float), content_ext - vp_ext)
      let off = @tmath.clamp_f(ctrl.offset.peek(), (0.0 : Float), ctrl.max_extent)
      if self.children.length() > 0 {
        self.children[0].offset = match axis {
          Axis::Vertical => @t2d.Point::new((0.0 : Float), -off)
          Axis::Horizontal => @t2d.Point::new(-off, (0.0 : Float))
        }
      }
      sz
    }
    RenderKind::TextField(_, _, pref_w, font_size, _) => {
      let w = if constraints.has_bounded_width() {
        @tmath.min_f(pref_w, constraints.max_width)
      } else {
        pref_w
      }
      constraints.constrain(@t2d.Size::new(w, font_size + (20.0 : Float)))
    }
    RenderKind::AspectRatio(ratio) => {
      let r = if ratio > (0.0 : Float) { ratio } else { (1.0 : Float) }
      let target = if constraints.has_bounded_width() {
        let w = constraints.max_width
        let h = w / r
        if h <= constraints.max_height {
          @t2d.Size::new(w, h)
        } else {
          let h2 = constraints.max_height
          @t2d.Size::new(h2 * r, h2)
        }
      } else if constraints.has_bounded_height() {
        let h = constraints.max_height
        @t2d.Size::new(h * r, h)
      } else {
        match self.child_or_zero() {
          Some(c) => {
            let csz = c.layout(constraints.loosen())
            @t2d.Size::new(csz.width, csz.width / r)
          }
          None => @t2d.Size::zero()
        }
      }
      let sz = constraints.constrain(target)
      if self.children.length() > 0 {
        let _ = self.children[0].layout(BoxConstraints::tight(sz))
        self.children[0].offset = @t2d.Point::zero()
      }
      sz
    }
    RenderKind::FittedBox(_, _) => {
      if self.children.length() == 0 {
        constraints.constrain(@t2d.Size::zero())
      } else {
        let csz = self.children[0].layout(BoxConstraints::unbounded())
        self.children[0].offset = @t2d.Point::zero()
        constraints.constrain(csz)
      }
    }
    RenderKind::FractionallySizedBox(wf, hf, al) => {
      let self_sz = constraints.constrain(
        @t2d.Size::new(
          if constraints.has_bounded_width() { constraints.max_width } else { (0.0 : Float) },
          if constraints.has_bounded_height() { constraints.max_height } else { (0.0 : Float) },
        ),
      )
      if self.children.length() > 0 {
        let cw = match wf {
          Some(f) => self_sz.width * f
          None => self_sz.width
        }
        let ch = match hf {
          Some(f) => self_sz.height * f
          None => self_sz.height
        }
        let cc = BoxConstraints::new(
          min_width=if wf is Some(_) { cw } else { (0.0 : Float) },
          max_width=cw,
          min_height=if hf is Some(_) { ch } else { (0.0 : Float) },
          max_height=ch,
        )
        let csz = self.children[0].layout(cc)
        self.children[0].offset = al.along_offset(self_sz, csz)
      }
      self_sz
    }
    RenderKind::IntrinsicWidth => {
      if self.children.length() == 0 {
        constraints.constrain(@t2d.Size::zero())
      } else {
        let iw = self.children[0].compute_max_intrinsic_width(constraints.max_height)
        let w = @tmath.clamp_f(iw, constraints.min_width, constraints.max_width)
        let cc = BoxConstraints::new(
          min_width=w,
          max_width=w,
          min_height=constraints.min_height,
          max_height=constraints.max_height,
        )
        let csz = self.children[0].layout(cc)
        self.children[0].offset = @t2d.Point::zero()
        constraints.constrain(csz)
      }
    }
    RenderKind::IntrinsicHeight => {
      if self.children.length() == 0 {
        constraints.constrain(@t2d.Size::zero())
      } else {
        let ih = self.children[0].compute_max_intrinsic_height(constraints.max_width)
        let h = @tmath.clamp_f(ih, constraints.min_height, constraints.max_height)
        let cc = BoxConstraints::new(
          min_width=constraints.min_width,
          max_width=constraints.max_width,
          min_height=h,
          max_height=h,
        )
        let csz = self.children[0].layout(cc)
        self.children[0].offset = @t2d.Point::zero()
        constraints.constrain(csz)
      }
    }
    RenderKind::Offstage(off) => {
      if off {
        constraints.constrain(@t2d.Size::zero())
      } else if self.children.length() > 0 {
        let csz = self.children[0].layout(constraints)
        self.children[0].offset = @t2d.Point::zero()
        csz
      } else {
        constraints.constrain(@t2d.Size::zero())
      }
    }
    RenderKind::LayoutBuilder(signal) => {
      // Publish the incoming constraints so the owning element can rebuild its
      // child responsively on the next frame.
      let _ = signal.set_eq(constraints)
      if self.children.length() > 0 {
        let csz = self.children[0].layout(constraints)
        self.children[0].offset = @t2d.Point::zero()
        csz
      } else {
        constraints.constrain(@t2d.Size::zero())
      }
    }
    RenderKind::CustomMultiChildLayout(delegate) =>
      delegate(constraints, MultiChildLayoutHelper::{ nodes: self.children })
    RenderKind::SliverViewport(_, _, _) => self.layout_viewport(constraints)
    RenderKind::GridLayout(_, _, _, _, _) => self.layout_grid(constraints)
    RenderKind::SplitView(_, _, _, _) => self.layout_split(constraints)
    RenderKind::TextureLayer(_, _, dst) =>
      constraints.constrain(@t2d.Size::new(dst.width, dst.height))
    RenderKind::LeaderLayer(_) | RenderKind::FollowerLayer(_, _) =>
      if self.children.length() > 0 {
        let csz = self.children[0].layout(constraints)
        self.children[0].offset = @t2d.Point::zero()
        csz
      } else {
        constraints.constrain(@t2d.Size::zero())
      }
    RenderKind::SliverToBoxAdapter | RenderKind::SliverPadding(_) =>
      if self.children.length() > 0 {
        let csz = self.children[0].layout(constraints)
        self.children[0].offset = @t2d.Point::zero()
        csz
      } else {
        constraints.constrain(@t2d.Size::zero())
      }
    RenderKind::SliverFixedExtentList(_, _, _)
    | RenderKind::SliverList(_, _, _)
    | RenderKind::SliverGrid(_, _, _, _, _)
    | RenderKind::SliverPersistentHeader(_, _, _) =>
      constraints.constrain(
        @t2d.Size::new(
          if constraints.has_bounded_width() { constraints.max_width } else { (0.0 : Float) },
          if constraints.has_bounded_height() { constraints.max_height } else { (0.0 : Float) },
        ),
      )
    RenderKind::Custom(ro) =>
      ro.perform_layout(constraints, RenderChildren::{ nodes: self.children })
  }
  self.size = sz
  sz
}

///|
fn paint_decorated_box(
  canvas : @t2d.Canvas,
  size : @t2d.Size,
  d : DecoratedProps,
) -> Unit {
  let rect = @t2d.Rect::from_size(size)
  let rrect = @t2d.RRect::per_corner(rect, d.tl, d.tr, d.br, d.bl)
  match d.shadow_color {
    Some(sc) =>
      if d.shadow_blur > (0.0 : Float) {
        canvas.draw_rrect_shadow(
          rrect,
          @t2d.BoxShadow::new(sc, dx=d.shadow_dx, dy=d.shadow_dy, blur=d.shadow_blur),
        )
      }
    None => ()
  }
  if d.fill is Some(_) || d.shader is Some(_) || d.border_color is Some(_) {
    let style = match (d.fill is Some(_) || d.shader is Some(_), d.border_color is Some(_) && d.border_width > (0.0 : Float)) {
      (true, true) => @t2d.PaintStyle::StrokeAndFill
      (true, false) => @t2d.PaintStyle::Fill
      (false, true) => @t2d.PaintStyle::Stroke
      (false, false) => @t2d.PaintStyle::Fill
    }
    let fill_col = match d.fill {
      Some(c) => c
      None => @t2d.Color::transparent()
    }
    let bcol = match d.border_color {
      Some(c) => c
      None => fill_col
    }
    let p = @t2d.Paint::new(
      color=if style == @t2d.PaintStyle::Stroke { bcol } else { fill_col },
      style~,
      stroke_width=d.border_width,
      shader?=d.shader,
    )
    if style == @t2d.PaintStyle::StrokeAndFill {
      // Pass fill first then crisp border via StrokeAndFill color convention in prim2d
      canvas.draw_rrect(
        rrect,
        @t2d.Paint::new(color=fill_col, style=@t2d.PaintStyle::Fill, shader?=d.shader),
      )
      canvas.draw_rrect(
        rrect,
        @t2d.Paint::new(color=bcol, style=@t2d.PaintStyle::Stroke, stroke_width=d.border_width),
      )
    } else {
      canvas.draw_rrect(rrect, p)
    }
  }
}

///|
pub fn RenderNode::build_layer(self : RenderNode) -> Layer {
  if self.is_repaint_boundary && !self.needs_paint {
    self.stable_frames = self.stable_frames + 1
    match self.promoted_image {
      Some(img) =>
        return Layer::Texture(
          img,
          @t2d.Rect::new((0.0 : Float), (0.0 : Float), self.size.width, self.size.height),
          @t2d.Rect::new((0.0 : Float), (0.0 : Float), self.size.width, self.size.height),
        )
      None => ()
    }
    match self.cached_dl {
      Some(dl) => return Layer::Picture(dl)
      None => ()
    }
  }
  self.needs_paint = false
  // A repaint invalidates any promoted texture and resets stability.
  self.stable_frames = 0
  self.promoted_image = None
  let layer = self.paint_subtree_layer()
  if self.is_repaint_boundary {
    let dl = layer.to_display_list()
    self.cached_dl = Some(dl)
    Layer::Picture(dl)
  } else {
    layer
  }
}

///|
pub fn RenderNode::stable_frames(self : RenderNode) -> Int {
  self.stable_frames
}

///|
pub fn RenderNode::set_promoted_image(self : RenderNode, img : @t2d.Image2D?) -> Unit {
  self.promoted_image = img
}

///|
pub fn RenderNode::promoted_image(self : RenderNode) -> @t2d.Image2D? {
  self.promoted_image
}

///|
pub fn RenderNode::render_id(self : RenderNode) -> Int {
  self.id
}

///|
pub fn RenderNode::cached_display_list(self : RenderNode) -> @t2d.DisplayList? {
  self.cached_dl
}

///|
fn RenderNode::paint_children_layers(self : RenderNode) -> Array[Layer] {
  let out : Array[Layer] = []
  for ch in self.children {
    let cl = ch.build_layer()
    if ch.offset.x != (0.0 : Float) || ch.offset.y != (0.0 : Float) {
      out.push(Layer::Offset(ch.offset.x, ch.offset.y, [cl]))
    } else {
      out.push(cl)
    }
  }
  out
}

///|
fn RenderNode::paint_subtree_layer(self : RenderNode) -> Layer {
  match self.kind {
    RenderKind::Decorated(d) => {
      let c = @t2d.Canvas::new()
      paint_decorated_box(c, self.size, d)
      let bg = Layer::Picture(c.finish())
      let kids = self.paint_children_layers()
      let all : Array[Layer] = [bg]
      for k in kids {
        all.push(k)
      }
      Layer::Container(all)
    }
    RenderKind::ClipRect | RenderKind::ListView(_, _, _) | RenderKind::ScrollViewport(_, _) | RenderKind::SliverViewport(_, _, _) => {
      let kids = self.paint_children_layers()
      Layer::ClipRect(@t2d.Rect::from_size(self.size), kids)
    }
    RenderKind::ClipRRect(rad) =>
      Layer::ClipRRect(
        @t2d.RRect::uniform(@t2d.Rect::from_size(self.size), rad),
        self.paint_children_layers(),
      )
    RenderKind::Opacity(a) => Layer::Opacity(a, self.paint_children_layers())
    RenderKind::Transform(mat) => Layer::Transform(mat, self.paint_children_layers())
    RenderKind::BackdropFilter(sigma, rad, tint) => {
      let c = @t2d.Canvas::new()
      c.draw_rrect(
        @t2d.RRect::uniform(@t2d.Rect::from_size(self.size), rad),
        @t2d.Paint::fill(tint),
      )
      let tint_layer = Layer::Picture(c.finish())
      let kids = self.paint_children_layers()
      let all : Array[Layer] = [tint_layer]
      for k in kids {
        all.push(k)
      }
      Layer::ClipRRect(
        @t2d.RRect::uniform(@t2d.Rect::from_size(self.size), rad),
        [
          Layer::BackdropFilter(
            @t2d.Rect::from_size(self.size),
            @t2d.ImageFilter::Blur(sigma, sigma, @t2d.TileMode::Clamp, None),
            all,
          ),
        ],
      )
    }
    RenderKind::Text(_, _, _, _, _) => {
      let c = @t2d.Canvas::new()
      match self.text_para {
        Some(p) => c.draw_paragraph(p, @t2d.Point::zero())
        None => ()
      }
      Layer::Picture(c.finish())
    }
    RenderKind::Image(img, _, _) => {
      let c = @t2d.Canvas::new()
      c.draw_image_rect(
        img,
        @t2d.Rect::new(
          (0.0 : Float),
          (0.0 : Float),
          Float::from_int(img.width),
          Float::from_int(img.height),
        ),
        @t2d.Rect::from_size(self.size),
      )
      Layer::Picture(c.finish())
    }
    RenderKind::CustomPaint(_, painter) => {
      let c = @t2d.Canvas::new()
      painter(c, self.size)
      Layer::Picture(c.finish())
    }
    RenderKind::TextField(ctrl, placeholder, _, font_size, theme) => {
      let c = @t2d.Canvas::new()
      let rect = @t2d.Rect::from_size(self.size)
      let rrect = @t2d.RRect::uniform(rect, theme.radius_sm)
      let is_foc = ctrl.focused.peek()
      c.draw_rrect(rrect, @t2d.Paint::fill(theme.colors.surface_variant))
      c.draw_rrect(
        rrect,
        @t2d.Paint::stroke(
          if is_foc { theme.colors.primary } else { theme.colors.border },
          if is_foc { (2.0 : Float) } else { (1.0 : Float) },
        ),
      )
      let txt = ctrl.display_text()
      let shown = if txt == "" { placeholder } else { txt }
      let tcol = if txt == "" { theme.colors.text_secondary } else { theme.colors.text_primary }
      let para = @t2d.ParagraphBuilder::new()
        .add_text(
          shown,
          style=@t2d.TextStyle::new(font=theme.font, font_size~, color=tcol),
        )
        .build()
      para.layout(self.size.width - (20.0 : Float))
      let pad_x = (10.0 : Float)
      let pad_y = if ctrl.multiline {
        (8.0 : Float)
      } else {
        @tmath.max_f((4.0 : Float), (self.size.height - para.height()) * (0.5 : Float))
      }
      if is_foc && txt != "" {
        let (s0, s1) = ctrl.selection_range()
        if s0 < s1 {
          let sel_col = @t2d.Color::rgba(
            theme.colors.primary.r,
            theme.colors.primary.g,
            theme.colors.primary.b,
            (0.32 : Float),
          )
          for box_r in para.get_boxes_for_range(s0, s1) {
            c.draw_rect(
              @t2d.Rect::new(pad_x + box_r.x, pad_y + box_r.y, box_r.width, box_r.height),
              @t2d.Paint::fill(sel_col),
            )
          }
        }
      }
      c.draw_paragraph(para, @t2d.Point::new(pad_x, pad_y))
      if is_foc && ctrl.blink_phase < 0.55 {
        let pos : @t2d.TextPosition = @t2d.TextPosition::new(
          if txt == "" { 0 } else { ctrl.cursor.peek() },
          0,
        )
        let cr = para.get_caret_rect(pos)
        c.draw_rect(
          @t2d.Rect::new(pad_x + cr.x, pad_y + cr.y, (2.0 : Float), cr.height),
          @t2d.Paint::fill(theme.colors.primary),
        )
      }
      Layer::Picture(c.finish())
    }
    RenderKind::TextureLayer(img, src, dst) => Layer::Texture(img, src, dst)
    RenderKind::LeaderLayer(link) => Layer::Leader(link, self.paint_children_layers())
    RenderKind::FollowerLayer(link, offset) =>
      Layer::Follower(link, offset, self.paint_children_layers())
    RenderKind::SplitView(axis, _, _, handle) => {
      let kids = self.paint_children_layers()
      let c = @t2d.Canvas::new()
      let col = @t2d.Color::from_rgba8(54, 66, 98)
      let n = self.children.length()
      for i = 0; i < n - 1; i = i + 1 {
        let ch = self.children[i]
        let rect = match axis {
          Axis::Horizontal =>
            @t2d.Rect::new(ch.offset.x + ch.size.width, (0.0 : Float), handle, self.size.height)
          Axis::Vertical =>
            @t2d.Rect::new((0.0 : Float), ch.offset.y + ch.size.height, self.size.width, handle)
        }
        c.draw_rect(rect, @t2d.Paint::fill(col))
      }
      let all : Array[Layer] = []
      for k in kids {
        all.push(k)
      }
      all.push(Layer::Picture(c.finish()))
      Layer::Container(all)
    }
    RenderKind::FittedBox(fit, al) => {
      if self.children.length() == 0 {
        Layer::Container([])
      } else {
        let csz = self.children[0].size
        let (sx, sy) = fitted_box_scale(fit, csz, self.size)
        let scaled = @t2d.Size::new(csz.width * sx, csz.height * sy)
        let off = al.along_offset(self.size, scaled)
        let mat = @t2d.Matrix3::translate(off.x, off.y).concat(
          @t2d.Matrix3::scale(sx, sy),
        )
        Layer::Transform(mat, self.paint_children_layers())
      }
    }
    RenderKind::Offstage(off) =>
      if off {
        Layer::Container([])
      } else {
        Layer::Container(self.paint_children_layers())
      }
    RenderKind::Custom(ro) => {
      let c = @t2d.Canvas::new()
      ro.paint(c, RenderChildren::{ nodes: self.children })
      Layer::Picture(c.finish())
    }
    _ => Layer::Container(self.paint_children_layers())
  }
}

///|
fn fitted_box_scale(
  fit : BoxFit,
  child : @t2d.Size,
  target : @t2d.Size,
) -> (Float, Float) {
  let cw = if child.width > (0.0 : Float) { child.width } else { (1.0 : Float) }
  let ch = if child.height > (0.0 : Float) { child.height } else { (1.0 : Float) }
  let rx = target.width / cw
  let ry = target.height / ch
  match fit {
    BoxFit::Fill => (rx, ry)
    BoxFit::Contain => {
      let s = @tmath.min_f(rx, ry)
      (s, s)
    }
    BoxFit::Cover => {
      let s = @tmath.max_f(rx, ry)
      (s, s)
    }
    BoxFit::FitWidth => (rx, rx)
    BoxFit::FitHeight => (ry, ry)
    BoxFit::None => ((1.0 : Float), (1.0 : Float))
    BoxFit::ScaleDown => {
      let s = @tmath.min_f(@tmath.min_f(rx, ry), (1.0 : Float))
      (s, s)
    }
  }
}

///|
pub fn RenderNode::hit_test(
  self : RenderNode,
  local_pos : @t2d.Point,
  out : Array[HitTestEntry],
) -> Bool {
  if local_pos.x < (0.0 : Float) ||
    local_pos.y < (0.0 : Float) ||
    local_pos.x >= self.size.width ||
    local_pos.y >= self.size.height {
    return false
  }
  let mapped_pos = match self.kind {
    RenderKind::Transform(mat) =>
      match mat.invert() {
        Some(inv) => inv.map_point(local_pos)
        None => return false
      }
    _ => local_pos
  }
  let stop_on_hit = match self.kind {
    RenderKind::Stack(_) => true
    _ => false
  }
  let mut child_hit = false
  let mut i = self.children.length() - 1
  // Custom render objects drive their own child hit-testing via the trait.
  let skip_generic_children = self.kind is RenderKind::Custom(_)
  while i >= 0 && !skip_generic_children {
    let ch = self.children[i]
    let child_local = mapped_pos.sub(ch.offset)
    if ch.hit_test(child_local, out) {
      child_hit = true
      if stop_on_hit {
        break
      }
    }
    i = i - 1
  }
  match self.kind {
    RenderKind::Gesture(cbs) => {
      out.push({ node_id: self.id, local_pos: mapped_pos, callbacks: cbs })
      true
    }
    RenderKind::TextField(ctrl, _, _, font_size, theme) => {
      let tf_offset = fn(pt : @t2d.Point) -> Int {
        let txt = ctrl.text.peek()
        if txt == "" {
          return 0
        }
        let p = @t2d.ParagraphBuilder::new()
          .add_text(
            txt,
            style=@t2d.TextStyle::new(font=theme.font, font_size~),
          )
          .build()
        p.layout(self.size.width - (20.0 : Float))
        let pad_y = if ctrl.multiline {
          (8.0 : Float)
        } else {
          @tmath.max_f((4.0 : Float), (self.size.height - p.height()) * (0.5 : Float))
        }
        p.get_position_for_offset(
          @t2d.Point::new(pt.x - (10.0 : Float), pt.y - pad_y),
        ).offset
      }
      let cbs : GestureCallbacks = {
        ..GestureCallbacks::empty(),
        cursor: Some(@plat.CursorShape::IBeam),
        on_tap: Some(fn() {
          ctrl.focused.set(true)
          ctrl.blink_phase = 0.0
          let off = tf_offset(mapped_pos)
          let now = @rhi.Swapchain::time()
          if now - ctrl.last_tap_time < 0.35 &&
            (off - ctrl.last_tap_pos).abs() <= 2 {
            ctrl.tap_count = ctrl.tap_count + 1
            if ctrl.tap_count >= 3 {
              ctrl.select_all()
              ctrl.tap_count = 0
            } else {
              ctrl.select_word_at(off)
            }
          } else {
            ctrl.tap_count = 1
            ctrl.cursor.set(off)
            ctrl.sel_anchor.set(off)
          }
          ctrl.last_tap_time = now
          ctrl.last_tap_pos = off
        }),
        on_drag_start: Some(fn(p) {
          ctrl.focused.set(true)
          ctrl.blink_phase = 0.0
          let off = tf_offset(p)
          ctrl.sel_anchor.set(off)
          ctrl.cursor.set(off)
        }),
        on_drag_update: Some(fn(p, _delta) {
          let off = tf_offset(p)
          ctrl.cursor.set(off)
        }),
      }
      out.push({ node_id: self.id, local_pos: mapped_pos, callbacks: cbs })
      true
    }
    RenderKind::ListView(_, _, ctrl) => {
      let cbs : GestureCallbacks = {
        ..GestureCallbacks::empty(),
        on_scroll: Some(fn(_dx, dy) { ctrl.scroll_by(-dy * (42.0 : Float)) }),
        on_drag_update: Some(fn(_p, delta) { ctrl.scroll_by(-delta.y) }),
      }
      out.push({ node_id: self.id, local_pos: mapped_pos, callbacks: cbs })
      true
    }
    RenderKind::ScrollViewport(ctrl, axis) => {
      let cbs : GestureCallbacks = {
        ..GestureCallbacks::empty(),
        on_scroll: Some(fn(dx, dy) {
          let d = match axis {
            Axis::Vertical => -dy
            Axis::Horizontal => if dx != (0.0 : Float) { -dx } else { -dy }
          }
          ctrl.scroll_by(d * (42.0 : Float))
        }),
        on_drag_update: Some(fn(_p, delta) {
          let d = match axis {
            Axis::Vertical => -delta.y
            Axis::Horizontal => -delta.x
          }
          ctrl.scroll_by(d)
        }),
      }
      out.push({ node_id: self.id, local_pos: mapped_pos, callbacks: cbs })
      true
    }
    RenderKind::SliverViewport(ctrl, axis, _) => {
      let cbs : GestureCallbacks = {
        ..GestureCallbacks::empty(),
        on_scroll: Some(fn(dx, dy) {
          let d = match axis {
            Axis::Vertical => -dy
            Axis::Horizontal => if dx != (0.0 : Float) { -dx } else { -dy }
          }
          ctrl.scroll_by(d * (42.0 : Float))
        }),
        on_drag_update: Some(fn(_p, delta) {
          let d = match axis {
            Axis::Vertical => -delta.y
            Axis::Horizontal => -delta.x
          }
          ctrl.scroll_by(d)
        }),
      }
      out.push({ node_id: self.id, local_pos: mapped_pos, callbacks: cbs })
      true
    }
    RenderKind::SplitView(axis, ctrl, min_sizes, handle) => {
      let n = self.children.length()
      let mut handle_hit = false
      let main_extent = match axis {
        Axis::Horizontal => self.size.width
        Axis::Vertical => self.size.height
      }
      for i = 0; i < n - 1; i = i + 1 {
        let ch = self.children[i]
        let h_start = match axis {
          Axis::Horizontal => ch.offset.x + ch.size.width
          Axis::Vertical => ch.offset.y + ch.size.height
        }
        let mp = match axis {
          Axis::Horizontal => mapped_pos.x
          Axis::Vertical => mapped_pos.y
        }
        if mp >= h_start && mp < h_start + handle {
          let idx = i
          let cbs : GestureCallbacks = {
            ..GestureCallbacks::empty(),
            cursor: Some(match axis {
              Axis::Horizontal => @plat.CursorShape::HResize
              Axis::Vertical => @plat.CursorShape::VResize
            }),
            on_drag_update: Some(fn(_p, delta) {
              let d = match axis {
                Axis::Horizontal => delta.x
                Axis::Vertical => delta.y
              }
              shift_split_ratio(ctrl, idx, d, main_extent, handle, min_sizes, n)
            }),
          }
          out.push({ node_id: self.id, local_pos: mapped_pos, callbacks: cbs })
          handle_hit = true
          break
        }
      }
      child_hit || handle_hit
    }
    RenderKind::Decorated(_) => child_hit || true
    RenderKind::Custom(ro) =>
      ro.hit_test(mapped_pos, out, RenderChildren::{ nodes: self.children })
    _ => child_hit
  }
}

///|
pub fn RenderNode::count_nodes(self : RenderNode) -> Int {
  let mut total = 1
  for ch in self.children {
    total = total + ch.count_nodes()
  }
  total
}

///|
#derive(Eq, Debug)
pub(all) enum SemanticsRole {
  Generic
  Button
  TextField
  Text
  Image
  List
}

///|
pub(all) struct SemanticsNode {
  id : Int
  role : SemanticsRole
  label : String
  bounds : @t2d.Rect
  focused : Bool
  children : Array[SemanticsNode]
}

///|
pub fn RenderNode::build_semantics(
  self : RenderNode,
  origin? : @t2d.Point = @t2d.Point::zero(),
) -> SemanticsNode {
  let pos = origin.add(self.offset)
  let bounds = @t2d.Rect::new(pos.x, pos.y, self.size.width, self.size.height)
  let (role, label, focused) = match self.kind {
    RenderKind::Text(t, _, _, _, _) => (SemanticsRole::Text, t, false)
    RenderKind::TextField(ctrl, ph, _, _, _) =>
      (
        SemanticsRole::TextField,
        if ctrl.display_text() == "" { ph } else { ctrl.display_text() },
        ctrl.focused.peek(),
      )
    RenderKind::Image(_, _, _) => (SemanticsRole::Image, "image", false)
    RenderKind::ListView(_, _, _) | RenderKind::ScrollViewport(_, _) =>
      (SemanticsRole::List, "list", false)
    RenderKind::Gesture(cbs) =>
      if cbs.on_tap is Some(_) {
        (SemanticsRole::Button, "button", false)
      } else {
        (SemanticsRole::Generic, "", false)
      }
    _ => (SemanticsRole::Generic, "", false)
  }
  let kids : Array[SemanticsNode] = []
  for ch in self.children {
    kids.push(ch.build_semantics(origin=pos))
  }
  { id: self.id, role, label, bounds, focused, children: kids }
}

///|
pub fn RenderNode::debug_draw_bounds(
  self : RenderNode,
  canvas : @t2d.Canvas,
  origin? : @t2d.Point = @t2d.Point::zero(),
  depth? : Int = 0,
) -> Unit {
  let pos = origin.add(self.offset)
  let col = match depth % 4 {
    0 => @t2d.Color::from_rgba8(80, 220, 255, a=180)
    1 => @t2d.Color::from_rgba8(120, 255, 140, a=180)
    2 => @t2d.Color::from_rgba8(255, 200, 80, a=180)
    _ => @t2d.Color::from_rgba8(255, 110, 180, a=180)
  }
  canvas.draw_rect(
    @t2d.Rect::new(pos.x, pos.y, self.size.width, self.size.height),
    @t2d.Paint::stroke(col, (1.0 : Float)),
  )
  for ch in self.children {
    ch.debug_draw_bounds(canvas, origin=pos, depth=depth + 1)
  }
}
