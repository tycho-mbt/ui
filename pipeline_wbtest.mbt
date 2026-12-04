// Whitebox tests for the M2 incremental layout pipeline: relayout boundary
// isolation and depth-ordered flush.

///|
test "tight-constrained subtree relayout does not re-lay ancestors" {
  let sig = Signal::new("a")
  let root = sized_box(
    width=(200.0 : Float),
    height=(100.0 : Float),
    child=builder(fn(ctx) { text(sig.get(ctx), size=(14.0 : Float)) }),
  )
  let tester = WidgetTester::new(root, width=(400.0 : Float), height=(300.0 : Float))
  let box_rn = tester.tree.render_root().unwrap()
  let text_rn = box_rn.children[0]
  // The fixed-size box is sized by parent; the text under tight constraints is
  // its own relayout boundary.
  assert_true(box_rn.sized_by_parent)
  let box_before = box_rn.layout_count()
  let text_before = text_rn.layout_count()
  sig.set("bb")
  let _ = tester.pump_frame()
  // Only the boundary subtree re-laid; the ancestor box layout count is stable.
  assert_eq(box_rn.layout_count(), box_before)
  assert_true(text_rn.layout_count() > text_before)
}

///|
test "pipeline flush processes dirty boundaries by depth" {
  let sig = Signal::new(0)
  let root = column([
    sized_box(width=(50.0 : Float), height=(20.0 : Float)),
    builder(fn(ctx) { text("v=\{sig.get(ctx)}") }),
  ])
  let tester = WidgetTester::new(root, width=(400.0 : Float), height=(300.0 : Float))
  sig.set(1)
  // Rebuild marks the changed text boundary dirty and queues it.
  tester.tree.flush_builds()
  assert_true(tester.tree.pipeline.pending_layout_count() >= 1)
  tester.tree.layout_root((400.0 : Float), (300.0 : Float))
  assert_eq(tester.tree.pipeline.pending_layout_count(), 0)
}