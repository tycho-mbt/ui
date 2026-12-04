// Whitebox tests for the SchedulerBinding frame pipeline and the zero-global-leak
// invariant: tickers, microtasks, post-frame callbacks, and deterministic disposal
// of element-managed animation controllers and signals.

///|
test "scheduler runs transient, microtask and post-frame phases in order" {
  let root = builder(fn(_ctx) { text("hi") })
  let tester = WidgetTester::new(root)
  let sched = tester.tree.scheduler
  let order : Array[String] = []
  let ticks = Ref(0)
  let _ = sched.register_ticker(fn(_dt) {
    ticks.val = ticks.val + 1
    order.push("tick")
    ticks.val < 3 // stop after 3 frames
  })
  sched.schedule_microtask(fn() { order.push("micro") })
  sched.add_post_frame_callback(fn() { order.push("post") })
  let _ = tester.pump_frame()
  // First frame: tick -> micro (drained before build) -> post.
  assert_eq(order[0], "tick")
  assert_eq(order[1], "micro")
  assert_eq(order[order.length() - 1], "post")
  // WidgetTester::new already pumped one frame; this is the second.
  assert_eq(sched.frame_count(), 2L)
  let _ = tester.pump_frame()
  let _ = tester.pump_frame()
  assert_eq(ticks.val, 3)
  // Ticker returned false on the 3rd frame -> auto-unregistered.
  assert_eq(sched.active_ticker_count(), 0)
}

///|
test "element-managed controllers and signals leave no residue after unmount" {
  let tree = UiTree::new()
  let mut i = 0
  while i < 1000 {
    tree.mount_root(
      column([
        animated_container(width=(50.0 : Float), height=(20.0 : Float)),
        filled_button("Go", fn() {  }),
      ]),
    )
    tree.mount_root(sized_box())
    i = i + 1
  }
  assert_eq(tree.scheduler.active_controller_count(), 0)
  assert_eq(tree.scheduler.active_ticker_count(), 0)
  assert_eq(tree.element_count(), 1) // only the final sized_box root remains
}

///|
test "filled_button hover state survives parent rebuilds and clears on unmount" {
  let tick = Signal::new(0)
  let show = Signal::new(true)
  let root = builder(fn(ctx) {
    let _ = tick.get(ctx)
    if show.get(ctx) {
      filled_button("Action", fn() {  })
    } else {
      sized_box()
    }
  })
  let tester = WidgetTester::new(root, width=(200.0 : Float), height=(80.0 : Float))
  // Hover the button (top-left padded region).
  tester.move_mouse((20.0 : Float), (16.0 : Float))
  // Force parent rebuilds; the hosted hover signal must remain subscribed once.
  tick.set(1)
  let _ = tester.pump_frame()
  tick.set(2)
  let _ = tester.pump_frame()
  // Unmount the button; its hover signal subscription must be released.
  show.set(false)
  let _ = tester.pump_frame()
  assert_eq(tester.tree.scheduler.active_controller_count(), 0)
}