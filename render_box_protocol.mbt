// Intrinsic sizing and baseline protocol on the built-in RenderNode (M2).
//
// These answer "how wide/tall does this subtree need to be at minimum/maximum"
// and "where is the text baseline", enabling IntrinsicWidth/Height, Baseline
// cross-axis alignment, FittedBox, AspectRatio and GridLayout Auto tracks.
//
// Custom open-protocol render objects (RenderKind::Custom) fall back to their
// last laid-out size, since the M1 RenderObject trait intentionally stays minimal.

///|
fn RenderNode::child_or_zero(self : RenderNode) -> RenderNode? {
  if self.children.length() > 0 {
    Some(self.children[0])
  } else {
    None
  }
}

///|
fn text_paragraph(
  content : String,
  style : @t2d.TextStyle,
  align : @t2d.TextAlign,
  max_lines : Int,
  ellipsis : String,
  max_width : Float,
) -> @t2d.Paragraph {
  let para = @t2d.ParagraphBuilder::new(
    style=@t2d.ParagraphStyle::new(align~, max_lines~, ellipsis~),
  )
    .add_text(content, style~)
    .build()
  para.layout(max_width)
  para
}

///|
pub fn RenderNode::compute_max_intrinsic_width(
  self : RenderNode,
  height : Float,
) -> Float {
  match self.kind {
    RenderKind::Box(Some(w), _) => w
    RenderKind::Box(None, _) =>
      match self.child_or_zero() {
        Some(c) => c.compute_max_intrinsic_width(height)
        None => (0.0 : Float)
      }
    RenderKind::Padding(ins) =>
      match self.child_or_zero() {
        Some(c) =>
          c.compute_max_intrinsic_width(
            @tmath.max_f((0.0 : Float), height - ins.vertical()),
          ) + ins.horizontal()
        None => ins.horizontal()
      }
    RenderKind::Flex(Axis::Horizontal, _, _, _, gap) => {
      let mut total = (0.0 : Float)
      let n = self.children.length()
      for c in self.children {
        total = total + c.compute_max_intrinsic_width(height)
      }
      if n > 1 {
        total = total + gap * Float::from_int(n - 1)
      }
      total
    }
    RenderKind::Flex(Axis::Vertical, _, _, _, _) => {
      let mut m = (0.0 : Float)
      for c in self.children {
        let w = c.compute_max_intrinsic_width(height)
        if w > m {
          m = w
        }
      }
      m
    }
    RenderKind::Stack(_) | RenderKind::Wrap(_, _) => {
      let mut m = (0.0 : Float)
      for c in self.children {
        let w = c.compute_max_intrinsic_width(height)
        if w > m {
          m = w
        }
      }
      m
    }
    RenderKind::Text(content, style, align, max_lines, ellipsis) =>
      text_paragraph(content, style, align, max_lines, ellipsis, INF).width()
    RenderKind::Image(_, w, _) => w
    RenderKind::CustomPaint(pref, _) => pref.width
    RenderKind::TextField(_, _, pref_w, _, _) => pref_w
    RenderKind::AspectRatio(ratio) =>
      match self.child_or_zero() {
        Some(c) => {
          let ch = c.compute_max_intrinsic_height(INF)
          @tmath.max_f(c.compute_max_intrinsic_width(height), ch * ratio)
        }
        None => (0.0 : Float)
      }
    RenderKind::IntrinsicWidth | RenderKind::IntrinsicHeight =>
      match self.child_or_zero() {
        Some(c) => c.compute_max_intrinsic_width(height)
        None => (0.0 : Float)
      }
    RenderKind::Custom(_) => self.size.width
    _ =>
      match self.child_or_zero() {
        Some(c) => c.compute_max_intrinsic_width(height)
        None => (0.0 : Float)
      }
  }
}

///|
pub fn RenderNode::compute_min_intrinsic_width(
  self : RenderNode,
  height : Float,
) -> Float {
  match self.kind {
    RenderKind::Text(content, style, _, _, _) => {
      // Longest unbreakable word approximated from the font size.
      let mut longest = 0
      let mut cur = 0
      for ch in content {
        if ch == ' ' || ch == '\n' || ch == '\t' {
          if cur > longest {
            longest = cur
          }
          cur = 0
        } else {
          cur = cur + 1
        }
      }
      if cur > longest {
        longest = cur
      }
      style.font_size * (0.6 : Float) * Float::from_int(longest)
    }
    RenderKind::Flex(Axis::Horizontal, _, _, _, gap) => {
      let mut total = (0.0 : Float)
      let n = self.children.length()
      for c in self.children {
        total = total + c.compute_min_intrinsic_width(height)
      }
      if n > 1 {
        total = total + gap * Float::from_int(n - 1)
      }
      total
    }
    _ => self.compute_max_intrinsic_width(height)
  }
}

///|
pub fn RenderNode::compute_max_intrinsic_height(
  self : RenderNode,
  width : Float,
) -> Float {
  match self.kind {
    RenderKind::Box(_, Some(h)) => h
    RenderKind::Box(_, None) =>
      match self.child_or_zero() {
        Some(c) => c.compute_max_intrinsic_height(width)
        None => (0.0 : Float)
      }
    RenderKind::Padding(ins) =>
      match self.child_or_zero() {
        Some(c) =>
          c.compute_max_intrinsic_height(
            @tmath.max_f((0.0 : Float), width - ins.horizontal()),
          ) + ins.vertical()
        None => ins.vertical()
      }
    RenderKind::Flex(Axis::Vertical, _, _, _, gap) => {
      let mut total = (0.0 : Float)
      let n = self.children.length()
      for c in self.children {
        total = total + c.compute_max_intrinsic_height(width)
      }
      if n > 1 {
        total = total + gap * Float::from_int(n - 1)
      }
      total
    }
    RenderKind::Flex(Axis::Horizontal, _, _, _, _) => {
      let mut m = (0.0 : Float)
      for c in self.children {
        let h = c.compute_max_intrinsic_height(width)
        if h > m {
          m = h
        }
      }
      m
    }
    RenderKind::Stack(_) => {
      let mut m = (0.0 : Float)
      for c in self.children {
        let h = c.compute_max_intrinsic_height(width)
        if h > m {
          m = h
        }
      }
      m
    }
    RenderKind::Wrap(_, run_spacing) => {
      // Approximate: lay children out greedily at `width`.
      let mut x = (0.0 : Float)
      let mut y = (0.0 : Float)
      let mut row_h = (0.0 : Float)
      for c in self.children {
        let cw = c.compute_max_intrinsic_height(INF)
        let _ = cw
        let csz_w = c.compute_max_intrinsic_width(INF)
        let csz_h = c.compute_max_intrinsic_height(csz_w)
        if x > (0.0 : Float) && x + csz_w > width {
          x = (0.0 : Float)
          y = y + row_h + run_spacing
          row_h = (0.0 : Float)
        }
        x = x + csz_w
        if csz_h > row_h {
          row_h = csz_h
        }
      }
      y + row_h
    }
    RenderKind::Text(content, style, align, max_lines, ellipsis) =>
      text_paragraph(content, style, align, max_lines, ellipsis, width).height()
    RenderKind::Image(_, _, h) => h
    RenderKind::CustomPaint(pref, _) => pref.height
    RenderKind::TextField(_, _, _, font_size, _) => font_size + (20.0 : Float)
    RenderKind::AspectRatio(ratio) =>
      match self.child_or_zero() {
        Some(c) => {
          let cw = c.compute_max_intrinsic_width(width)
          @tmath.max_f(c.compute_max_intrinsic_height(width), cw / ratio)
        }
        None => (0.0 : Float)
      }
    RenderKind::Custom(_) => self.size.height
    _ =>
      match self.child_or_zero() {
        Some(c) => c.compute_max_intrinsic_height(width)
        None => (0.0 : Float)
      }
  }
}

///|
pub fn RenderNode::compute_min_intrinsic_height(
  self : RenderNode,
  width : Float,
) -> Float {
  self.compute_max_intrinsic_height(width)
}

///|
/// Distance from the top of this node to its first text baseline, or None when
/// the subtree has no text. Used by CrossAxisAlignment::Baseline.
pub fn RenderNode::compute_baseline(
  self : RenderNode,
  baseline : TextBaseline,
) -> Float? {
  match self.kind {
    RenderKind::Text(content, style, align, max_lines, ellipsis) => {
      let para = text_paragraph(content, style, align, max_lines, ellipsis, INF)
      let metrics = para.line_metrics()
      if metrics.length() > 0 {
        let lm = metrics[0]
        match baseline {
          TextBaseline::Alphabetic => Some(lm.baseline)
          TextBaseline::Ideographic => Some(lm.y + lm.height)
        }
      } else {
        None
      }
    }
    RenderKind::Padding(ins) =>
      match self.child_or_zero() {
        Some(c) =>
          match c.compute_baseline(baseline) {
            Some(b) => Some(b + ins.top)
            None => None
          }
        None => None
      }
    RenderKind::Flex(Axis::Horizontal, _, _, _, _) => {
      let mut m : Float? = None
      for c in self.children {
        match c.compute_baseline(baseline) {
          Some(b) =>
            match m {
              Some(prev) => if b > prev { m = Some(b) }
              None => m = Some(b)
            }
          None => ()
        }
      }
      m
    }
    RenderKind::Custom(_) => None
    _ =>
      match self.child_or_zero() {
        Some(c) => c.compute_baseline(baseline)
        None => None
      }
  }
}