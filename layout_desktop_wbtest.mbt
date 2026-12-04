// Whitebox tests for M2 Qt-style desktop layout: GridLayout track resolution and
// spanning, SplitView pane sizing and handle dragging with min-size clamping.

///|
test "grid layout resolves fixed/fr tracks and spanning" {
  let root = grid_layout(
    columns=[TrackSize::Fixed((100.0 : Float)), TrackSize::Fr((1.0 : Float)), TrackSize::Fixed((50.0 : Float))],
    rows=[TrackSize::Fixed((40.0 : Float))],
    col_gap=(10.0 : Float),
    [
      (GridPlacement::new(0, 0), sized_box()),
      (GridPlacement::new(0, 1), sized_box()),
      (GridPlacement::new(0, 2), sized_box()),
    ],
  )
  let tester = WidgetTester::new(root, width=(300.0 : Float), height=(100.0 : Float))
  let grid = tester.tree.render_root().unwrap()
  // Fixed 100 + 50 + gaps 20 = 170; Fr column gets 300 - 170 = 130.
  assert_eq(grid.children[0].offset.x, (0.0 : Float))
  assert_eq(grid.children[0].size.width, (100.0 : Float))
  assert_eq(grid.children[1].offset.x, (110.0 : Float))
  assert_eq(grid.children[1].size.width, (130.0 : Float))
  assert_eq(grid.children[2].offset.x, (250.0 : Float))
  assert_eq(grid.children[2].size.width, (50.0 : Float))
}

///|
test "grid placement spans multiple columns" {
  let root = grid_layout(
    columns=[TrackSize::Fixed((100.0 : Float)), TrackSize::Fixed((100.0 : Float))],
    rows=[TrackSize::Fixed((40.0 : Float))],
    col_gap=(10.0 : Float),
    [(GridPlacement::new(0, 0, col_span=2), sized_box())],
  )
  let tester = WidgetTester::new(root, width=(300.0 : Float), height=(100.0 : Float))
  let grid = tester.tree.render_root().unwrap()
  // Span covers 100 + gap 10 + 100 = 210.
  assert_eq(grid.children[0].size.width, (210.0 : Float))
}

///|
test "split view sizes panes by ratio and clamps drag to min sizes" {
  let ctrl = SplitController::new([(1.0 : Float), (1.0 : Float)])
  let root = split_view(
    controller=ctrl,
    min_sizes=[(80.0 : Float), (80.0 : Float)],
    handle_thickness=(6.0 : Float),
    [sized_box(), sized_box()],
  )
  let tester = WidgetTester::new(root, width=(300.0 : Float), height=(100.0 : Float))
  let split = tester.tree.render_root().unwrap()
  // available = 300 - 6 = 294; equal ratios -> 147 each.
  assert_eq(split.children[0].size.width, (147.0 : Float))
  assert_eq(split.children[1].size.width, (147.0 : Float))
  // Drag the boundary right by 50px -> first pane grows.
  shift_split_ratio(ctrl, 0, (50.0 : Float), (300.0 : Float), (6.0 : Float), [(80.0 : Float), (80.0 : Float)], 2)
  let _ = tester.pump_frame()
  assert_true(split.children[0].size.width > (147.0 : Float))
  // Drag far left -> first pane clamps to its 80px minimum.
  shift_split_ratio(ctrl, 0, (-1000.0 : Float), (300.0 : Float), (6.0 : Float), [(80.0 : Float), (80.0 : Float)], 2)
  let _ = tester.pump_frame()
  assert_eq(split.children[0].size.width, (80.0 : Float))
}

///|
test "split view handle drag via gesture arena updates ratios" {
  let ctrl = SplitController::new([(1.0 : Float), (1.0 : Float)])
  let root = split_view(
    controller=ctrl,
    handle_thickness=(6.0 : Float),
    [sized_box(), sized_box()],
  )
  let tester = WidgetTester::new(root, width=(300.0 : Float), height=(100.0 : Float))
  let split = tester.tree.render_root().unwrap()
  let before = split.children[0].size.width
  // Handle sits at x in [147, 153). Drag it right by 40px.
  let p0 = @t2d.Point::new((150.0 : Float), (50.0 : Float))
  let hits = tester.tree.hit_test(p0)
  tester.arena.handle_down(0, p0, hits)
  tester.arena.handle_move(0, @t2d.Point::new((190.0 : Float), (50.0 : Float)))
  tester.arena.handle_up(0, @t2d.Point::new((190.0 : Float), (50.0 : Float)), true)
  let _ = tester.pump_frame()
  assert_true(split.children[0].size.width > before)
}