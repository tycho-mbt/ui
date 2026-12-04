// Whitebox tests for M2 advanced box layout: AspectRatio, FittedBox,
// FractionallySizedBox, IntrinsicWidth, Offstage, Baseline alignment and
// responsive LayoutBuilder.

///|
test "aspect ratio sizes child to width/height ratio" {
  let root = center(aspect_ratio((2.0 : Float), sized_box()))
  let tester = WidgetTester::new(root, width=(400.0 : Float), height=(300.0 : Float))
  let rn = tester.tree.render_root().unwrap()
  assert_eq(rn.children[0].size, @t2d.Size::new((400.0 : Float), (200.0 : Float)))
}

///|
test "fractionally sized box scales child to a fraction of bounds" {
  let root = fractionally_sized_box(
    width_factor=(0.5 : Float),
    height_factor=(0.25 : Float),
    sized_box(),
  )
  let tester = WidgetTester::new(root, width=(400.0 : Float), height=(200.0 : Float))
  let rn = tester.tree.render_root().unwrap()
  assert_eq(rn.children[0].size, @t2d.Size::new((200.0 : Float), (50.0 : Float)))
}

///|
test "intrinsic width sizes to child max intrinsic width" {
  let root = center(intrinsic_width(text("hello", size=(10.0 : Float))))
  let tester = WidgetTester::new(root, width=(400.0 : Float), height=(100.0 : Float))
  let rn = tester.tree.render_root().unwrap()
  // The intrinsic-width node should be narrower than the full viewport.
  assert_true(rn.children[0].size.width < (400.0 : Float))
  assert_true(rn.children[0].size.width > (0.0 : Float))
}

///|
test "offstage hides child with zero size" {
  let hidden = center(offstage(offstage=true, sized_box(width=(50.0 : Float), height=(50.0 : Float))))
  let t1 = WidgetTester::new(hidden, width=(200.0 : Float), height=(200.0 : Float))
  assert_eq(t1.tree.render_root().unwrap().children[0].size, @t2d.Size::zero())
  let shown = center(offstage(offstage=false, sized_box(width=(50.0 : Float), height=(50.0 : Float))))
  let t2 = WidgetTester::new(shown, width=(200.0 : Float), height=(200.0 : Float))
  assert_eq(t2.tree.render_root().unwrap().children[0].size, @t2d.Size::new((50.0 : Float), (50.0 : Float)))
}

///|
test "baseline cross-axis alignment aligns text baselines" {
  let root = row(
    cross_axis=CrossAxisAlignment::Baseline,
    main_size=MainAxisSize::Min,
    [text("a", size=(12.0 : Float)), text("b", size=(28.0 : Float))],
  )
  let tester = WidgetTester::new(root, width=(400.0 : Float), height=(100.0 : Float))
  let flex = tester.tree.render_root().unwrap()
  let c0 = flex.children[0]
  let c1 = flex.children[1]
  let b0 = c0.compute_baseline(TextBaseline::Alphabetic).unwrap()
  let b1 = c1.compute_baseline(TextBaseline::Alphabetic).unwrap()
  let world0 = c0.offset.y + b0
  let world1 = c1.offset.y + b1
  assert_true((world0 - world1).abs() < (0.5 : Float))
}

///|
test "layout builder responds to available width" {
  let narrow = Ref(0)
  let wide = Ref(0)
  let mk = fn() -> Widget {
    layout_builder(fn(_ctx, c) {
      if c.max_width < (600.0 : Float) {
        narrow.val = narrow.val + 1
        text("narrow")
      } else {
        wide.val = wide.val + 1
        row([text("side"), text("main")])
      }
    })
  }
  let t1 = WidgetTester::new(mk(), width=(400.0 : Float), height=(200.0 : Float))
  let _ = t1.pump_frame()
  let _ = t1.pump_frame()
  assert_true(narrow.val >= 1)
  assert_eq(wide.val, 0)
  let t2 = WidgetTester::new(mk(), width=(900.0 : Float), height=(200.0 : Float))
  let _ = t2.pump_frame()
  let _ = t2.pump_frame()
  assert_true(wide.val >= 1)
}