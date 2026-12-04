// Whitebox tests for M2 follow-ups: programmatic scroll animation / fling,
// CustomMultiChildLayout, variable-list scroll-offset correction, and the
// RepaintBoundary offscreen-cache promotion policy.

///|
test "scroll controller animate_to reaches target via scheduler" {
  let sc = ScrollController::new()
  let root = custom_scroll_view(
    controller=sc,
    [sliver_fixed_extent_list(item_count=1000, item_extent=(40.0 : Float), sc, fn(_c, i) { text("r\{i}") })],
  )
  let tester = WidgetTester::new(root, width=(400.0 : Float), height=(400.0 : Float))
  sc.animate_to((200.0 : Float), duration_sec=0.2)
  for _i = 0; _i < 20; _i = _i + 1 {
    let _ = tester.pump_frame()
  }
  assert_true((sc.offset.peek() - (200.0 : Float)).abs() < (1.0 : Float))
  assert_true(!sc.is_active())
}

///|
test "scroll controller fling advances and settles" {
  let sc = ScrollController::new()
  let root = custom_scroll_view(
    controller=sc,
    [sliver_fixed_extent_list(item_count=1000, item_extent=(40.0 : Float), sc, fn(_c, i) { text("r\{i}") })],
  )
  let tester = WidgetTester::new(root, width=(400.0 : Float), height=(400.0 : Float))
  sc.fling((600.0 : Float))
  assert_true(sc.is_active())
  let mut frames = 0
  while sc.is_active() && frames < 500 {
    let _ = tester.pump_frame()
    frames = frames + 1
  }
  assert_true(sc.offset.peek() > (0.0 : Float))
  assert_true(!sc.is_active())
}

///|
test "custom multi child layout delegate positions children" {
  let root = custom_multi_child_layout(
    fn(constraints, helper) {
      let _ = helper.layout_child(0, BoxConstraints::tight(@t2d.Size::new((50.0 : Float), (30.0 : Float))))
      let _ = helper.layout_child(1, BoxConstraints::tight(@t2d.Size::new((60.0 : Float), (20.0 : Float))))
      helper.position_child(0, @t2d.Point::new((10.0 : Float), (10.0 : Float)))
      helper.position_child(1, @t2d.Point::new((70.0 : Float), (10.0 : Float)))
      constraints.constrain(@t2d.Size::new((140.0 : Float), (50.0 : Float)))
    },
    [sized_box(), sized_box()],
  )
  let tester = WidgetTester::new(center(root), width=(400.0 : Float), height=(200.0 : Float))
  let mc = tester.tree.render_root().unwrap().children[0]
  assert_eq(mc.children[0].offset, @t2d.Point::new((10.0 : Float), (10.0 : Float)))
  assert_eq(mc.children[0].size, @t2d.Size::new((50.0 : Float), (30.0 : Float)))
  assert_eq(mc.children[1].offset.x, (70.0 : Float))
}

///|
test "repaint cache promotion policy and LRU eviction" {
  assert_true(!RepaintBoundaryCache::should_promote(2))
  assert_true(RepaintBoundaryCache::should_promote(3))
  let cache = RepaintBoundaryCache::new(budget_bytes=1000)
  // Each 10x10 entry = 400 bytes; three entries exceed 1000 -> LRU evicted.
  let _ = cache.note_use(1, (10.0 : Float), (10.0 : Float))
  let _ = cache.note_use(2, (10.0 : Float), (10.0 : Float))
  let evicted = cache.note_use(3, (10.0 : Float), (10.0 : Float))
  assert_eq(evicted, [1])
  assert_eq(cache.entry_count(), 2)
  assert_true(cache.used_bytes() <= 1000)
}

///|
test "stable repaint boundary accumulates frames and becomes promotable" {
  let root = repaint_boundary(
    sized_box(width=(80.0 : Float), height=(40.0 : Float), child=text("static")),
  )
  let tester = WidgetTester::new(root, width=(200.0 : Float), height=(100.0 : Float))
  let rb = tester.tree.render_root().unwrap()
  for _i = 0; _i < 4; _i = _i + 1 {
    let _ = tester.pump_frame()
  }
  assert_true(rb.stable_frames() >= 3)
  let candidates : Array[RenderNode] = []
  collect_promotable_boundaries(rb, candidates)
  assert_eq(candidates.length(), 1)
}