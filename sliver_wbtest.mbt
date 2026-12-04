// Whitebox tests for the M2 sliver engine: viewport composition, pinned headers,
// grid geometry, virtualization bounds, and scroll physics.

///|
test "custom scroll view composes banner, pinned header and list" {
  let sc = ScrollController::new()
  let root = custom_scroll_view(
    controller=sc,
    [
      sliver_to_box_adapter(sized_box(height=(100.0 : Float))),
      sliver_persistent_header(
        pinned=true,
        min_extent=(40.0 : Float),
        max_extent=(60.0 : Float),
        sized_box(height=(60.0 : Float)),
      ),
      sliver_fixed_extent_list(item_count=1000, item_extent=(40.0 : Float), sc, fn(_ctx, i) {
        text("row \{i}")
      }),
    ],
  )
  let tester = WidgetTester::new(root, width=(400.0 : Float), height=(400.0 : Float))
  let vp = tester.tree.render_root().unwrap()
  // Total scroll extent = 100 + 60 + 1000*40 = 40160; max = 40160 - 400.
  assert_eq(sc.max_extent, (39760.0 : Float))
  let initial_elems = tester.element_count()
  assert_true(initial_elems < 80)
  sc.jump_to((500.0 : Float))
  let _ = tester.pump_frame()
  // Pinned header sticks to the viewport top once scrolled past its origin.
  let header = vp.children[1]
  assert_eq(header.offset.y, (0.0 : Float))
  // Virtualization stays bounded after a large scroll.
  sc.jump_to((5000.0 : Float))
  let _ = tester.pump_frame()
  assert_true(tester.element_count() < 80)
}

///|
test "sliver grid positions items in rows and columns" {
  let sc = ScrollController::new()
  let root = custom_scroll_view(
    controller=sc,
    [
      sliver_grid(
        cross_count=3,
        item_count=12,
        main_extent=(50.0 : Float),
        sc,
        fn(_ctx, i) { sized_box(width=(10.0 : Float), height=(50.0 : Float)) },
        main_spacing=(10.0 : Float),
        cross_spacing=(10.0 : Float),
      ),
    ],
  )
  let tester = WidgetTester::new(root, width=(320.0 : Float), height=(400.0 : Float))
  let vp = tester.tree.render_root().unwrap()
  let grid = vp.children[0]
  // 4 rows * 50 + 3 gaps * 10 = 230 scroll extent.
  assert_eq(sc.max_extent, (0.0 : Float)) // 230 < 400 viewport -> no scroll
  // First item at (0,0); second column offset = cell_cross + spacing.
  assert_eq(grid.children[0].offset, @t2d.Point::zero())
  assert_true(grid.children[1].offset.x > (0.0 : Float))
  // Fourth item starts the second row (main offset 60).
  assert_eq(grid.children[3].offset.y, (60.0 : Float))
}

///|
test "variable sliver list virtualizes with bounded elements" {
  let sc = ScrollController::new()
  let root = custom_scroll_view(
    controller=sc,
    [
      sliver_list(item_count=100000, estimated_item_extent=(40.0 : Float), sc, fn(_ctx, i) {
        text("item \{i}")
      }),
    ],
  )
  let tester = WidgetTester::new(root, width=(400.0 : Float), height=(400.0 : Float))
  assert_true(tester.element_count() < 80)
  sc.jump_to((40000.0 : Float))
  let _ = tester.pump_frame()
  assert_true(tester.element_count() < 80)
}

///|
test "clamping physics hard-clamps and bouncing resists overscroll" {
  let clamp = ClampingScrollPhysics::new()
  let m = ScrollMetrics::new((0.0 : Float), (0.0 : Float), (100.0 : Float), (50.0 : Float))
  assert_eq(ScrollPhysics::clamp_pixels(clamp, (150.0 : Float), m), (100.0 : Float))
  assert_eq(ScrollPhysics::clamp_pixels(clamp, (-20.0 : Float), m), (0.0 : Float))
  let bounce = BouncingScrollPhysics::new()
  let over = ScrollPhysics::clamp_pixels(bounce, (150.0 : Float), m)
  assert_true(over > (100.0 : Float) && over < (150.0 : Float))
}

///|
test "scroll position fling settles via ballistic tick" {
  let pos = ScrollPosition::new()
  pos.set_metrics((0.0 : Float), (1000.0 : Float), (200.0 : Float))
  assert_true(pos.fling((800.0 : Float)))
  assert_eq(pos.activity(), ScrollActivity::Ballistic)
  let mut frames = 0
  while pos.ballistic_tick(0.016) && frames < 1000 {
    frames = frames + 1
  }
  assert_eq(pos.activity(), ScrollActivity::Idle)
  assert_true(pos.pixels() > (0.0 : Float))
  assert_true(pos.pixels() <= (1000.0 : Float))
}