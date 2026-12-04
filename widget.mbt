// Widget tree descriptors, Keys, BuildContext, Controllers, and declarative Widget constructors.

///|
pub(all) struct ElementId {
  id : Int
}

///|
pub struct BuildContext {
  priv elem_id : Int
  priv theme_ref : ThemeData
  // Owning tree, used to register signal dependencies against `elem_id`.
  // `None` for detached/spy contexts (e.g. building outside a mounted tree).
  priv tree : UiTree?
  // Active computed/effect dependency collector. `None` during ordinary builds;
  // set by `Computed::get` / `Effect::run` to flatten signal reads.
  priv dep_sink : Ref[Array[Dep]]?
}

///|
fn BuildContext::dep_sink(self : BuildContext) -> Ref[Array[Dep]]? {
  self.dep_sink
}

///|
fn BuildContext::with_dep_sink(
  self : BuildContext,
  sink : Ref[Array[Dep]],
) -> BuildContext {
  {
    elem_id: self.elem_id,
    theme_ref: self.theme_ref,
    tree: self.tree,
    dep_sink: Some(sink),
  }
}

///|
pub fn BuildContext::theme(self : BuildContext) -> ThemeData {
  self.theme_ref
}

///|
pub fn BuildContext::colors(self : BuildContext) -> ColorScheme {
  self.theme_ref.colors
}

///|
pub fn BuildContext::element_id(self : BuildContext) -> Int {
  self.elem_id
}

///|
pub struct ScrollController {
  offset : Signal[Float]
  priv mut max_extent : Float
  priv mut viewport_extent : Float
  // M2: item count for grid slivers and scroll physics for the owning viewport.
  mut item_count : Int
  physics : &ScrollPhysics
  // M2: programmatic animation and ballistic fling state, ticked by the scheduler.
  priv mut anim : AnimationController?
  priv mut velocity : Float
  priv mut ballistic : Bool
}

///|
pub fn ScrollController::new(
  initial_offset? : Float = (0.0 : Float),
  physics? : &ScrollPhysics = ClampingScrollPhysics::new(),
) -> ScrollController {
  {
    offset: Signal::new(@tmath.max_f((0.0 : Float), initial_offset)),
    max_extent: (0.0 : Float),
    viewport_extent: (400.0 : Float),
    item_count: 0,
    physics,
    anim: None,
    velocity: (0.0 : Float),
    ballistic: false,
  }
}

///|
pub fn ScrollController::scroll_by(self : ScrollController, delta : Float) -> Unit {
  let next = @tmath.clamp_f(self.offset.peek() + delta, (0.0 : Float), self.max_extent)
  if next != self.offset.peek() {
    self.offset.set(next)
  }
}

///|
pub fn ScrollController::jump_to(self : ScrollController, offset : Float) -> Unit {
  let next = @tmath.clamp_f(offset, (0.0 : Float), self.max_extent)
  if next != self.offset.peek() {
    self.offset.set(next)
  }
}

///|
/// Smoothly animate the scroll offset to `target` (M2). Driven by the owning
/// viewport's scheduler ticker.
pub fn ScrollController::animate_to(
  self : ScrollController,
  target : Float,
  duration_sec? : Double = 0.25,
  curve? : Curve = Curve::EaseOut,
) -> Unit {
  self.ballistic = false
  let a = AnimationController::new(
    initial=self.offset.peek(),
    duration_sec~,
    curve~,
  )
  a.animate_to(target)
  self.anim = Some(a)
}

///|
/// Start a ballistic fling with the given velocity (px/sec).
pub fn ScrollController::fling(self : ScrollController, velocity : Float) -> Unit {
  self.anim = None
  self.velocity = velocity
  self.ballistic = true
}

///|
pub fn ScrollController::is_active(self : ScrollController) -> Bool {
  match self.anim {
    Some(a) => if a.is_animating() { return true }
    None => ()
  }
  self.ballistic
}

///|
/// Advance programmatic animation / ballistic fling by `dt_sec`. Returns true
/// while still active. Called by the viewport's scheduler ticker.
pub fn ScrollController::tick(self : ScrollController, dt_sec : Double) -> Bool {
  match self.anim {
    Some(a) => {
      if a.is_animating() {
        let _ = a.tick(dt_sec)
        let next = @tmath.clamp_f(a.value.peek(), (0.0 : Float), self.max_extent)
        if next != self.offset.peek() {
          self.offset.set(next)
        }
        if !a.is_animating() {
          self.anim = None
        }
        return true
      } else {
        self.anim = None
      }
    }
    None => ()
  }
  if self.ballistic {
    let dt = Float::from_double(dt_sec)
    let m = ScrollMetrics::new(self.offset.peek(), (0.0 : Float), self.max_extent, self.viewport_extent)
    let acc = self.physics.ballistic_acceleration(self.offset.peek(), self.velocity, m)
    self.velocity = self.velocity + acc * dt
    let next = self.offset.peek() + self.velocity * dt
    self.offset.set(next)
    let settled = self.velocity.abs() < (2.0 : Float) && !m.out_of_range()
    if settled {
      self.offset.set(self.physics.clamp_pixels(self.offset.peek(), m))
      self.velocity = (0.0 : Float)
      self.ballistic = false
      return false
    }
    return true
  }
  false
}

///|
pub struct TextController {
  text : Signal[String]
  cursor : Signal[Int]
  sel_anchor : Signal[Int]
  focused : Signal[Bool]
  // IME preedit text, rendered after the committed text until committed.
  preedit : Signal[String]
  multiline : Bool
  max_lines : Int
  mut blink_phase : Double
  priv mut tap_count : Int
  priv undo_stack : Array[(String, Int)]
  priv redo_stack : Array[(String, Int)]
  priv mut last_tap_time : Double
  priv mut last_tap_pos : Int
}

///|
pub fn TextController::new(
  initial? : String = "",
  multiline? : Bool = false,
  max_lines? : Int = 1,
) -> TextController {
  let len = initial.length()
  {
    text: Signal::new(initial),
    cursor: Signal::new(len),
    sel_anchor: Signal::new(len),
    focused: Signal::new(false),
    preedit: Signal::new(""),
    multiline,
    max_lines,
    blink_phase: 0.0,
    tap_count: 0,
    undo_stack: [],
    redo_stack: [],
    last_tap_time: -10.0,
    last_tap_pos: -1,
  }
}

///|
fn TextController::push_undo(self : TextController) -> Unit {
  let snap = (self.text.peek(), self.cursor.peek())
  if self.undo_stack.length() >= 100 {
    let _ = self.undo_stack.remove(0)
  }
  self.undo_stack.push(snap)
  self.redo_stack.clear()
}

///|
pub fn TextController::selection_range(self : TextController) -> (Int, Int) {
  let len = self.text.peek().length()
  let a = clamp_i(self.sel_anchor.peek(), 0, len)
  let b = clamp_i(self.cursor.peek(), 0, len)
  if a <= b { (a, b) } else { (b, a) }
}

///|
pub fn TextController::selected_text(self : TextController) -> String {
  let (s0, s1) = self.selection_range()
  if s0 == s1 {
    ""
  } else {
    self.text.peek()[s0:s1].to_owned()
  }
}

///|
pub fn TextController::delete_selection(self : TextController) -> Bool {
  let (s0, s1) = self.selection_range()
  if s0 == s1 {
    return false
  }
  self.push_undo()
  let s = self.text.peek()
  let prefix = s[:s0].to_owned()
  let suffix = s[s1:].to_owned()
  self.text.set(prefix + suffix)
  self.cursor.set(s0)
  self.sel_anchor.set(s0)
  self.blink_phase = 0.0
  true
}

///|
pub fn TextController::display_text(self : TextController) -> String {
  self.text.peek() + self.preedit.peek()
}

///|
pub fn TextController::set_preedit(self : TextController, txt : String) -> Unit {
  self.preedit.set(txt)
  self.blink_phase = 0.0
}

///|
pub fn TextController::clear_preedit(self : TextController) -> Unit {
  self.preedit.set("")
}

///|
pub fn TextController::commit_preedit(self : TextController) -> Unit {
  let txt = self.preedit.peek()
  self.preedit.set("")
  if txt != "" {
    self.insert_text(txt)
  }
}

///|
pub fn TextController::insert_text(self : TextController, txt : String) -> Unit {
  if txt == "" {
    return
  }
  self.preedit.set("")
  self.push_undo()
  let (s0, s1) = self.selection_range()
  let s = self.text.peek()
  let prefix = s[:s0].to_owned()
  let suffix = s[s1:].to_owned()
  self.text.set(prefix + txt + suffix)
  let next_cur = s0 + txt.length()
  self.cursor.set(next_cur)
  self.sel_anchor.set(next_cur)
  self.blink_phase = 0.0
}

///|
pub fn TextController::insert_char(self : TextController, ch : Char) -> Unit {
  self.insert_text(ch.to_string())
}

///|
pub fn TextController::backspace(self : TextController) -> Unit {
  if self.delete_selection() {
    return
  }
  let s = self.text.peek()
  let cur = clamp_i(self.cursor.peek(), 0, s.length())
  if cur <= 0 {
    return
  }
  self.push_undo()
  let prefix = s[:cur - 1].to_owned()
  let suffix = s[cur:].to_owned()
  self.text.set(prefix + suffix)
  self.cursor.set(cur - 1)
  self.sel_anchor.set(cur - 1)
  self.blink_phase = 0.0
}

///|
pub fn TextController::delete_forward(self : TextController) -> Unit {
  if self.delete_selection() {
    return
  }
  let s = self.text.peek()
  let cur = clamp_i(self.cursor.peek(), 0, s.length())
  if cur >= s.length() {
    return
  }
  self.push_undo()
  let prefix = s[:cur].to_owned()
  let suffix = s[cur + 1:].to_owned()
  self.text.set(prefix + suffix)
  self.blink_phase = 0.0
}

///|
pub fn TextController::move_left(
  self : TextController,
  select? : Bool = false,
) -> Unit {
  let cur = self.cursor.peek()
  let next = if cur > 0 { cur - 1 } else { 0 }
  self.cursor.set(next)
  if !select {
    self.sel_anchor.set(next)
  }
  self.blink_phase = 0.0
}

///|
pub fn TextController::move_right(
  self : TextController,
  select? : Bool = false,
) -> Unit {
  let len = self.text.peek().length()
  let cur = self.cursor.peek()
  let next = if cur < len { cur + 1 } else { len }
  self.cursor.set(next)
  if !select {
    self.sel_anchor.set(next)
  }
  self.blink_phase = 0.0
}

///|
pub fn TextController::move_home(
  self : TextController,
  select? : Bool = false,
) -> Unit {
  self.cursor.set(0)
  if !select {
    self.sel_anchor.set(0)
  }
  self.blink_phase = 0.0
}

///|
pub fn TextController::move_end(
  self : TextController,
  select? : Bool = false,
) -> Unit {
  let len = self.text.peek().length()
  self.cursor.set(len)
  if !select {
    self.sel_anchor.set(len)
  }
  self.blink_phase = 0.0
}

///|
pub fn TextController::select_all(self : TextController) -> Unit {
  let len = self.text.peek().length()
  self.sel_anchor.set(0)
  self.cursor.set(len)
  self.blink_phase = 0.0
}

///|
fn is_word_char(c : Int) -> Bool {
  (c >= 48 && c <= 57) ||
  (c >= 65 && c <= 90) ||
  (c >= 97 && c <= 122) ||
  c == 95
}

///|
pub fn TextController::select_word_at(self : TextController, pos : Int) -> Unit {
  let s = self.text.peek()
  let n = s.length()
  if n == 0 {
    return
  }
  let p = clamp_i(pos, 0, n - 1)
  let mut l = p
  let mut r = p + 1
  if is_word_char(s[p].to_int()) {
    while l > 0 && is_word_char(s[l - 1].to_int()) {
      l = l - 1
    }
    while r < n && is_word_char(s[r].to_int()) {
      r = r + 1
    }
  }
  self.sel_anchor.set(l)
  self.cursor.set(r)
  self.blink_phase = 0.0
}

///|
pub fn TextController::undo(self : TextController) -> Unit {
  match self.undo_stack.pop() {
    Some((prev_txt, prev_cur)) => {
      self.redo_stack.push((self.text.peek(), self.cursor.peek()))
      self.text.set(prev_txt)
      self.cursor.set(prev_cur)
      self.sel_anchor.set(prev_cur)
      self.blink_phase = 0.0
    }
    None => ()
  }
}

///|
pub fn TextController::redo(self : TextController) -> Unit {
  match self.redo_stack.pop() {
    Some((next_txt, next_cur)) => {
      self.undo_stack.push((self.text.peek(), self.cursor.peek()))
      self.text.set(next_txt)
      self.cursor.set(next_cur)
      self.sel_anchor.set(next_cur)
      self.blink_phase = 0.0
    }
    None => ()
  }
}

///|
fn clamp_i(v : Int, lo : Int, hi : Int) -> Int {
  if v < lo { lo } else if v > hi { hi } else { v }
}

///|
pub(all) struct DecoratedProps {
  fill : @t2d.Color?
  shader : @t2d.Shader2D?
  border_color : @t2d.Color?
  border_width : Float
  tl : Float
  tr : Float
  br : Float
  bl : Float
  shadow_blur : Float
  shadow_dx : Float
  shadow_dy : Float
  shadow_color : @t2d.Color?
}

///|
pub fn DecoratedProps::new(
  fill? : @t2d.Color,
  shader? : @t2d.Shader2D,
  border_color? : @t2d.Color,
  border_width? : Float = (0.0 : Float),
  radius? : Float = (0.0 : Float),
  tl? : Float = (-1.0 : Float),
  tr? : Float = (-1.0 : Float),
  br? : Float = (-1.0 : Float),
  bl? : Float = (-1.0 : Float),
  shadow_blur? : Float = (0.0 : Float),
  shadow_dx? : Float = (0.0 : Float),
  shadow_dy? : Float = (4.0 : Float),
  shadow_color? : @t2d.Color,
) -> DecoratedProps {
  {
    fill,
    shader,
    border_color,
    border_width,
    tl: if tl >= (0.0 : Float) { tl } else { radius },
    tr: if tr >= (0.0 : Float) { tr } else { radius },
    br: if br >= (0.0 : Float) { br } else { radius },
    bl: if bl >= (0.0 : Float) { bl } else { radius },
    shadow_blur,
    shadow_dx,
    shadow_dy,
    shadow_color,
  }
}

///|
pub(all) struct FrameStats {
  build_ms : Double
  layout_ms : Double
  paint_ms : Double
  gpu_ms : Double
  element_count : Int
  render_count : Int
}

///|
priv enum WidgetKind {
  Builder(Int, (BuildContext) -> Widget) // type_tag, build_fn
  ThemeProvider(ThemeData, Widget)
  SizedBox(Float?, Float?, Widget?)
  Padding(EdgeInsets, Widget)
  Align(Alignment, Widget)
  ConstrainedBox(BoxConstraints, Widget)
  DecoratedBox(DecoratedProps, Widget?)
  Flex(Axis, MainAxisAlignment, CrossAxisAlignment, MainAxisSize, Float, Array[Widget])
  Expanded(Int, FlexFit, Widget)
  Stack(Alignment, Array[Widget])
  Positioned(Float?, Float?, Float?, Float?, Float?, Float?, Widget)
  Wrap(Float, Float, Array[Widget])
  ClipRect(Widget)
  ClipRRect(Float, Widget)
  Opacity(Float, Widget)
  Transform(@t2d.Matrix3, Widget)
  BackdropFilter(Float, Float, @t2d.Color, Widget) // blur_sigma, radius, tint
  RepaintBoundary(Widget)
  TextNode(String, @t2d.TextStyle, @t2d.TextAlign, Int, String)
  ImageNode(@t2d.Image2D, Float, Float)
  CustomPaint(@t2d.Size, (@t2d.Canvas, @t2d.Size) -> Unit)
  GestureNode(GestureCallbacks, Widget)
  ListViewBuilder(Int, Float, ScrollController, (BuildContext, Int) -> Widget)
  ScrollViewportNode(ScrollController, Axis, Widget)
  TextFieldNode(TextController, String, Float, Float) // ctrl, placeholder, width, font_size
  // M2 advanced box layout primitives.
  AspectRatioNode(Float, Widget)
  FittedBoxNode(BoxFit, Alignment, Widget)
  FractionallySizedBoxNode(Float?, Float?, Alignment, Widget)
  IntrinsicWidthNode(Widget)
  IntrinsicHeightNode(Widget)
  OffstageNode(Bool, Widget)
  LayoutBuilderNode(Signal[BoxConstraints], (BuildContext, BoxConstraints) -> Widget)
  CustomMultiChildLayoutNode((BoxConstraints, MultiChildLayoutHelper) -> @t2d.Size, Array[Widget])
  // M2 Sliver scrolling widgets.
  CustomScrollViewNode(ScrollController, Axis, Float, Array[Widget])
  SliverToBoxAdapterNode(Widget)
  SliverPaddingNode(EdgeInsets, Widget)
  SliverFixedExtentListNode(Int, Float, ScrollController, (BuildContext, Int) -> Widget)
  SliverListNode(Int, Float, ScrollController, (BuildContext, Int) -> Widget)
  SliverGridNode(Int, Float, Float, Float, ScrollController, (BuildContext, Int) -> Widget)
  SliverPersistentHeaderNode(Bool, Float, Float, Widget)
  // M2 Qt-style desktop layout widgets.
  GridLayoutNode(Array[TrackSize], Array[TrackSize], Float, Float, Array[GridPlacement], Array[Widget])
  SplitViewNode(Axis, SplitController, Array[Float], Float, Array[Widget])
  // M2 retained compositing layer widgets.
  TextureViewNode(@t2d.Image2D, @t2d.Rect, @t2d.Rect)
  LeaderLayerNode(LayerLink, Widget)
  FollowerLayerNode(LayerLink, @t2d.Point, Widget)
  // Open extension point: a user-defined widget driven by the WidgetImpl trait.
  Custom(&WidgetImpl)
}

///|
pub struct Widget {
  priv key : Key?
  priv kind : WidgetKind
}

///|
fn WidgetKind::tag(self : WidgetKind) -> Int {
  match self {
    Builder(tag, _) => 1000 + tag
    ThemeProvider(_, _) => 1
    SizedBox(_, _, _) => 2
    Padding(_, _) => 3
    Align(_, _) => 4
    ConstrainedBox(_, _) => 5
    DecoratedBox(_, _) => 6
    Flex(ax, _, _, _, _, _) => if ax == Axis::Horizontal { 7 } else { 8 }
    Expanded(_, _, _) => 9
    Stack(_, _) => 10
    Positioned(_, _, _, _, _, _, _) => 11
    Wrap(_, _, _) => 12
    ClipRect(_) => 13
    ClipRRect(_, _) => 14
    Opacity(_, _) => 15
    Transform(_, _) => 16
    BackdropFilter(_, _, _, _) => 17
    RepaintBoundary(_) => 18
    TextNode(_, _, _, _, _) => 19
    ImageNode(_, _, _) => 20
    CustomPaint(_, _) => 21
    GestureNode(_, _) => 22
    ListViewBuilder(_, _, _, _) => 23
    TextFieldNode(_, _, _, _) => 24
    ScrollViewportNode(_, _, _) => 25
    AspectRatioNode(_, _) => 26
    FittedBoxNode(_, _, _) => 27
    FractionallySizedBoxNode(_, _, _, _) => 28
    IntrinsicWidthNode(_) => 29
    IntrinsicHeightNode(_) => 30
    OffstageNode(_, _) => 31
    LayoutBuilderNode(_, _) => 32
    CustomMultiChildLayoutNode(_, _) => 45
    CustomScrollViewNode(_, _, _, _) => 33
    SliverToBoxAdapterNode(_) => 34
    SliverPaddingNode(_, _) => 35
    SliverFixedExtentListNode(_, _, _, _) => 36
    SliverListNode(_, _, _, _) => 37
    SliverGridNode(_, _, _, _, _, _) => 38
    SliverPersistentHeaderNode(_, _, _, _) => 39
    GridLayoutNode(_, _, _, _, _, _) => 40
    SplitViewNode(_, _, _, _, _) => 41
    TextureViewNode(_, _, _) => 42
    LeaderLayerNode(_, _) => 43
    FollowerLayerNode(_, _, _) => 44
    Custom(wimpl) => 2000000 + wimpl.type_id().id
  }
}

///|
pub fn builder(
  key? : Key,
  tag? : Int = 0,
  build : (BuildContext) -> Widget,
) -> Widget {
  { key, kind: WidgetKind::Builder(tag, build) }
}

///|
pub fn theme_provider(
  key? : Key,
  theme : ThemeData,
  child : Widget,
) -> Widget {
  { key, kind: WidgetKind::ThemeProvider(theme, child) }
}

///|
pub fn sized_box(
  key? : Key,
  width? : Float,
  height? : Float,
  child? : Widget,
) -> Widget {
  { key, kind: WidgetKind::SizedBox(width, height, child) }
}

///|
pub fn padding(
  key? : Key,
  insets : EdgeInsets,
  child : Widget,
) -> Widget {
  { key, kind: WidgetKind::Padding(insets, child) }
}

///|
pub fn align(
  key? : Key,
  alignment : Alignment,
  child : Widget,
) -> Widget {
  { key, kind: WidgetKind::Align(alignment, child) }
}

///|
pub fn center(key? : Key, child : Widget) -> Widget {
  align(key?=key, Alignment::center(), child)
}

///|
pub fn constrained_box(
  key? : Key,
  constraints : BoxConstraints,
  child : Widget,
) -> Widget {
  { key, kind: WidgetKind::ConstrainedBox(constraints, child) }
}

///|
pub fn decorated_box(
  key? : Key,
  decoration : DecoratedProps,
  child? : Widget,
) -> Widget {
  { key, kind: WidgetKind::DecoratedBox(decoration, child) }
}

///|
pub fn container(
  key? : Key,
  width? : Float,
  height? : Float,
  pad? : EdgeInsets,
  // Background / border / rounded corners / shadow live in `DecoratedProps`;
  // see `DecoratedProps::new` for the individual knobs.
  decoration? : DecoratedProps,
  alignment? : Alignment,
  child? : Widget,
) -> Widget {
  let mut w = child
  match alignment {
    Some(al) =>
      match w {
        Some(c) => w = Some(align(al, c))
        None => ()
      }
    None => ()
  }
  match pad {
    Some(p) =>
      match w {
        Some(c) => w = Some(padding(p, c))
        None => w = Some(sized_box(width=p.horizontal(), height=p.vertical()))
      }
    None => ()
  }
  match decoration {
    Some(deco) => w = Some(decorated_box(deco, child?=w))
    None => ()
  }
  if width is Some(_) || height is Some(_) {
    sized_box(key?=key, width?=width, height?=height, child?=w)
  } else {
    match w {
      Some(inner) => { key, kind: inner.kind }
      None => sized_box(key?=key)
    }
  }
}

///|
pub fn row(
  key? : Key,
  main_axis? : MainAxisAlignment = MainAxisAlignment::Start,
  cross_axis? : CrossAxisAlignment = CrossAxisAlignment::Center,
  main_size? : MainAxisSize = MainAxisSize::Max,
  gap? : Float = (0.0 : Float),
  children : Array[Widget],
) -> Widget {
  {
    key,
    kind: WidgetKind::Flex(
      Axis::Horizontal,
      main_axis,
      cross_axis,
      main_size,
      gap,
      children,
    ),
  }
}

///|
pub fn column(
  key? : Key,
  main_axis? : MainAxisAlignment = MainAxisAlignment::Start,
  cross_axis? : CrossAxisAlignment = CrossAxisAlignment::Start,
  main_size? : MainAxisSize = MainAxisSize::Max,
  gap? : Float = (0.0 : Float),
  children : Array[Widget],
) -> Widget {
  {
    key,
    kind: WidgetKind::Flex(
      Axis::Vertical,
      main_axis,
      cross_axis,
      main_size,
      gap,
      children,
    ),
  }
}

///|
pub fn expanded(
  key? : Key,
  flex? : Int = 1,
  child : Widget,
) -> Widget {
  { key, kind: WidgetKind::Expanded(flex, FlexFit::Tight, child) }
}

///|
pub fn flexible(
  key? : Key,
  flex? : Int = 1,
  fit? : FlexFit = FlexFit::Loose,
  child : Widget,
) -> Widget {
  { key, kind: WidgetKind::Expanded(flex, fit, child) }
}

///|
pub fn stack(
  key? : Key,
  alignment? : Alignment = Alignment::top_left(),
  children : Array[Widget],
) -> Widget {
  { key, kind: WidgetKind::Stack(alignment, children) }
}

///|
pub fn positioned(
  key? : Key,
  left? : Float,
  top? : Float,
  right? : Float,
  bottom? : Float,
  width? : Float,
  height? : Float,
  child : Widget,
) -> Widget {
  { key, kind: WidgetKind::Positioned(left, top, right, bottom, width, height, child) }
}

///|
pub fn wrap(
  key? : Key,
  spacing? : Float = (8.0 : Float),
  run_spacing? : Float = (8.0 : Float),
  children : Array[Widget],
) -> Widget {
  { key, kind: WidgetKind::Wrap(spacing, run_spacing, children) }
}

///|
pub fn clip_rect(key? : Key, child : Widget) -> Widget {
  { key, kind: WidgetKind::ClipRect(child) }
}

///|
pub fn clip_rrect(
  key? : Key,
  radius : Float,
  child : Widget,
) -> Widget {
  { key, kind: WidgetKind::ClipRRect(radius, child) }
}

///|
pub fn opacity(key? : Key, value : Float, child : Widget) -> Widget {
  { key, kind: WidgetKind::Opacity(value, child) }
}

///|
pub fn transform(
  key? : Key,
  matrix : @t2d.Matrix3,
  child : Widget,
) -> Widget {
  { key, kind: WidgetKind::Transform(matrix, child) }
}

///|
pub fn backdrop_filter(
  key? : Key,
  blur_sigma? : Float = (12.0 : Float),
  radius? : Float = (14.0 : Float),
  tint? : @t2d.Color = @t2d.Color::rgba((0.12 : Float), (0.15 : Float), (0.24 : Float), (0.72 : Float)),
  child : Widget,
) -> Widget {
  { key, kind: WidgetKind::BackdropFilter(blur_sigma, radius, tint, child) }
}

///|
pub fn repaint_boundary(key? : Key, child : Widget) -> Widget {
  { key, kind: WidgetKind::RepaintBoundary(child) }
}

///|
pub fn text(
  key? : Key,
  content : String,
  size? : Float = (15.0 : Float),
  color? : @t2d.Color,
  font? : @t2d.FontFace,
  align? : @t2d.TextAlign = @t2d.TextAlign::Left,
  max_lines? : Int = 0,
  ellipsis? : String = "",
) -> Widget {
  builder(key?=key, tag=190, fn(ctx) {
    let th = ctx.theme()
    let col = match color {
      Some(c) => c
      None => th.colors.text_primary
    }
    let f = match font {
      Some(ff) => ff
      None => th.font
    }
    let st = @t2d.TextStyle::new(font=f, font_size=size, color=col)
    { key: None, kind: WidgetKind::TextNode(content, st, align, max_lines, ellipsis) }
  })
}

///|
pub fn image_widget(
  key? : Key,
  img : @t2d.Image2D,
  width : Float,
  height : Float,
) -> Widget {
  { key, kind: WidgetKind::ImageNode(img, width, height) }
}

///|
pub fn custom_paint(
  key? : Key,
  size : @t2d.Size,
  painter : (@t2d.Canvas, @t2d.Size) -> Unit,
) -> Widget {
  { key, kind: WidgetKind::CustomPaint(size, painter) }
}

///|
pub fn gesture_detector(
  key? : Key,
  on_tap? : (() -> Unit),
  on_drag_start? : ((@t2d.Point) -> Unit),
  on_drag_update? : ((@t2d.Point, @t2d.Point) -> Unit),
  on_drag_end? : (() -> Unit),
  on_scroll? : ((Float, Float) -> Unit),
  child : Widget,
) -> Widget {
  let cbs : GestureCallbacks = {
    on_tap,
    on_drag_start,
    on_drag_update,
    on_drag_end,
    on_scroll,
    on_mouse_enter: None,
    on_mouse_exit: None,
    on_hover: None,
    cursor: None,
  }
  { key, kind: WidgetKind::GestureNode(cbs, child) }
}

///|
pub fn mouse_region(
  key? : Key,
  on_enter? : (() -> Unit),
  on_exit? : (() -> Unit),
  on_hover? : ((@t2d.Point) -> Unit),
  cursor? : @plat.CursorShape,
  child : Widget,
) -> Widget {
  let cbs : GestureCallbacks = {
    on_tap: None,
    on_drag_start: None,
    on_drag_update: None,
    on_drag_end: None,
    on_scroll: None,
    on_mouse_enter: on_enter,
    on_mouse_exit: on_exit,
    on_hover,
    cursor,
  }
  { key, kind: WidgetKind::GestureNode(cbs, child) }
}

///|
pub fn list_view_builder(
  key? : Key,
  item_count : Int,
  item_extent : Float,
  controller : ScrollController,
  item_builder : (BuildContext, Int) -> Widget,
) -> Widget {
  // M2 migration: a thin wrapper over the sliver engine, gaining unified scroll
  // physics, cache-extent optimization and pinned-header composition.
  custom_scroll_view(
    key?=key,
    controller=controller,
    [sliver_fixed_extent_list(item_count~, item_extent~, controller, item_builder)],
  )
}

///|
pub fn single_child_scroll_view(
  key? : Key,
  controller? : ScrollController,
  direction? : Axis = Axis::Vertical,
  child : Widget,
) -> Widget {
  let ctrl = match controller {
    Some(c) => c
    None => ScrollController::new()
  }
  // M2 migration: viewport + SliverToBoxAdapter sharing the unified ScrollPhysics.
  custom_scroll_view(
    key?=key,
    controller=ctrl,
    axis=direction,
    [sliver_to_box_adapter(child)],
  )
}

///|
pub fn text_field(
  key? : Key,
  controller : TextController,
  placeholder? : String = "Type here...",
  width? : Float = (260.0 : Float),
  font_size? : Float = (15.0 : Float),
) -> Widget {
  { key, kind: WidgetKind::TextFieldNode(controller, placeholder, width, font_size) }
}
