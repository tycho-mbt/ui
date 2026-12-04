// M2 scroll physics: ScrollMetrics, ScrollPhysics trait with Clamping (desktop /
// Android) and Bouncing (iOS / macOS) implementations, ScrollPosition and a
// ballistic (fling) activity. Pure math, deterministic and headless-testable.

///|
#derive(Eq, Debug)
pub(all) enum ScrollDirection {
  Idle
  Forward
  Reverse
}

///|
#derive(Eq, Debug)
pub(all) struct ScrollMetrics {
  pixels : Float
  min_scroll_extent : Float
  max_scroll_extent : Float
  viewport_extent : Float
}

///|
pub fn ScrollMetrics::new(
  pixels : Float,
  min_scroll_extent : Float,
  max_scroll_extent : Float,
  viewport_extent : Float,
) -> ScrollMetrics {
  { pixels, min_scroll_extent, max_scroll_extent, viewport_extent }
}

///|
pub fn ScrollMetrics::out_of_range(self : ScrollMetrics) -> Bool {
  self.pixels < self.min_scroll_extent || self.pixels > self.max_scroll_extent
}

///|
/// Scroll physics protocol. `clamp_pixels` resolves a raw pixel value against the
/// metrics (hard clamp vs resisted overscroll); `ballistic_acceleration` returns
/// the acceleration applied during a fling at the given position/velocity.
pub trait ScrollPhysics {
  clamp_pixels(Self, pixels : Float, metrics : ScrollMetrics) -> Float
  ballistic_acceleration(Self, pixels : Float, velocity : Float, metrics : ScrollMetrics) -> Float
  should_ballistic(Self, velocity : Float, metrics : ScrollMetrics) -> Bool
}

///|
/// Hard boundary clamp with friction deceleration (Windows/Linux/Android).
pub struct ClampingScrollPhysics {
  priv friction : Float
}

///|
pub fn ClampingScrollPhysics::new(friction? : Float = (0.015 : Float)) -> ClampingScrollPhysics {
  { friction }
}

///|
impl ScrollPhysics for ClampingScrollPhysics with clamp_pixels(_self, pixels, metrics) {
  @tmath.clamp_f(pixels, metrics.min_scroll_extent, metrics.max_scroll_extent)
}

///|
impl ScrollPhysics for ClampingScrollPhysics with ballistic_acceleration(self, _pixels, velocity, _metrics) {
  // Exponential friction opposing motion.
  -self.friction * velocity * (60.0 : Float)
}

///|
impl ScrollPhysics for ClampingScrollPhysics with should_ballistic(_self, velocity, _metrics) {
  velocity.abs() > (5.0 : Float)
}

///|
/// Resisted overscroll with under-damped spring return (macOS/iOS).
pub struct BouncingScrollPhysics {
  priv stiffness : Float
  priv damping : Float
  priv drag_factor : Float
}

///|
pub fn BouncingScrollPhysics::new(
  stiffness? : Float = (180.0 : Float),
  damping? : Float = (22.0 : Float),
  drag_factor? : Float = (0.5 : Float),
) -> BouncingScrollPhysics {
  { stiffness, damping, drag_factor }
}

///|
impl ScrollPhysics for BouncingScrollPhysics with clamp_pixels(self, pixels, metrics) {
  if pixels < metrics.min_scroll_extent {
    let over = metrics.min_scroll_extent - pixels
    metrics.min_scroll_extent - over * self.drag_factor
  } else if pixels > metrics.max_scroll_extent {
    let over = pixels - metrics.max_scroll_extent
    metrics.max_scroll_extent + over * self.drag_factor
  } else {
    pixels
  }
}

///|
impl ScrollPhysics for BouncingScrollPhysics with ballistic_acceleration(self, pixels, velocity, metrics) {
  if pixels < metrics.min_scroll_extent {
    let x = metrics.min_scroll_extent - pixels
    self.stiffness * x - self.damping * velocity
  } else if pixels > metrics.max_scroll_extent {
    let x = metrics.max_scroll_extent - pixels
    self.stiffness * x - self.damping * velocity
  } else {
    -self.damping * velocity * (0.1 : Float)
  }
}

///|
impl ScrollPhysics for BouncingScrollPhysics with should_ballistic(_self, velocity, metrics) {
  velocity.abs() > (5.0 : Float) || metrics.out_of_range()
}

///|
#derive(Eq, Debug)
pub(all) enum ScrollActivity {
  Idle
  Drag
  Ballistic
  Driven
}

///|
/// A scroll position holding pixels, velocity and the current activity. Driven by
/// user drag, programmatic animation or a ballistic fling ticked by the scheduler.
pub struct ScrollPosition {
  priv pixels : Signal[Float]
  priv mut velocity : Float
  priv mut activity : ScrollActivity
  priv mut min_extent : Float
  priv mut max_extent : Float
  priv mut viewport_extent : Float
  priv physics : &ScrollPhysics
}

///|
pub fn ScrollPosition::new(
  initial? : Float = (0.0 : Float),
  physics? : &ScrollPhysics = ClampingScrollPhysics::new(),
) -> ScrollPosition {
  {
    pixels: Signal::new(initial),
    velocity: (0.0 : Float),
    activity: ScrollActivity::Idle,
    min_extent: (0.0 : Float),
    max_extent: (0.0 : Float),
    viewport_extent: (0.0 : Float),
    physics,
  }
}

///|
pub fn ScrollPosition::pixels_signal(self : ScrollPosition) -> Signal[Float] {
  self.pixels
}

///|
pub fn ScrollPosition::pixels(self : ScrollPosition) -> Float {
  self.pixels.peek()
}

///|
pub fn ScrollPosition::activity(self : ScrollPosition) -> ScrollActivity {
  self.activity
}

///|
pub fn ScrollPosition::set_metrics(
  self : ScrollPosition,
  min_extent : Float,
  max_extent : Float,
  viewport_extent : Float,
) -> Unit {
  self.min_extent = min_extent
  self.max_extent = max_extent
  self.viewport_extent = viewport_extent
}

///|
pub fn ScrollPosition::metrics(self : ScrollPosition) -> ScrollMetrics {
  ScrollMetrics::new(self.pixels.peek(), self.min_extent, self.max_extent, self.viewport_extent)
}

///|
pub fn ScrollPosition::apply_user_offset(self : ScrollPosition, delta : Float) -> Float {
  self.activity = ScrollActivity::Drag
  let m = self.metrics()
  let next = self.physics.clamp_pixels(self.pixels.peek() + delta, m)
  let applied = next - self.pixels.peek()
  self.pixels.set(next)
  applied
}

///|
pub fn ScrollPosition::jump_to(self : ScrollPosition, pixels : Float) -> Unit {
  self.activity = ScrollActivity::Idle
  self.velocity = (0.0 : Float)
  let m = self.metrics()
  self.pixels.set(self.physics.clamp_pixels(pixels, m))
}

///|
pub fn ScrollPosition::fling(self : ScrollPosition, velocity : Float) -> Bool {
  let m = self.metrics()
  if self.physics.should_ballistic(velocity, m) {
    self.velocity = velocity
    self.activity = ScrollActivity::Ballistic
    true
  } else {
    self.activity = ScrollActivity::Idle
    false
  }
}

///|
/// Advance a ballistic activity by `dt_sec`. Returns true while still active.
pub fn ScrollPosition::ballistic_tick(self : ScrollPosition, dt_sec : Double) -> Bool {
  if self.activity != ScrollActivity::Ballistic {
    return false
  }
  let dt = Float::from_double(dt_sec)
  let m = self.metrics()
  let a = self.physics.ballistic_acceleration(self.pixels.peek(), self.velocity, m)
  self.velocity = self.velocity + a * dt
  let next = self.pixels.peek() + self.velocity * dt
  self.pixels.set(next)
  let settled = self.velocity.abs() < (2.0 : Float) && !m.out_of_range()
  let near_bound = (self.pixels.peek() - self.min_extent).abs() < (0.5 : Float) ||
    (self.pixels.peek() - self.max_extent).abs() < (0.5 : Float)
  if settled || (near_bound && self.velocity.abs() < (2.0 : Float)) {
    self.pixels.set(self.physics.clamp_pixels(self.pixels.peek(), m))
    self.velocity = (0.0 : Float)
    self.activity = ScrollActivity::Idle
    return false
  }
  true
}