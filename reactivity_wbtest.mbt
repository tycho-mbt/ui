// Whitebox tests for reactive engine v2: equality short-circuit, Connection,
// memoized Computed, diamond dependencies, batch(), Effect, and untrack().

///|
fn detached_ctx() -> BuildContext {
  { elem_id: 0, theme_ref: ThemeData::dark(), tree: None, dep_sink: None, }
}

///|
test "signal set_eq short-circuits unchanged writes" {
  let s = Signal::new(10)
  let hits = Ref(0)
  let _ = s.connect(fn(_v) { hits.val = hits.val + 1 })
  assert_true(s.set_eq(10) == false)
  assert_eq(hits.val, 0)
  assert_true(s.set_eq(11))
  assert_eq(hits.val, 1)
  assert_eq(s.peek(), 11)
}

///|
test "connection disconnect stops callbacks exactly once" {
  let s = Signal::new(0)
  let hits = Ref(0)
  let conn = s.connect(fn(_v) { hits.val = hits.val + 1 })
  s.set(1)
  assert_eq(hits.val, 1)
  assert_true(conn.is_active())
  conn.disconnect()
  assert_true(!conn.is_active())
  conn.disconnect()
  s.set(2)
  assert_eq(hits.val, 1)
  assert_eq(s.listener_count(), 0)
}

///|
test "computed memoizes until an upstream version changes" {
  let a = Signal::new(2)
  let runs = Ref(0)
  let c = Computed::new(fn(ctx) {
    runs.val = runs.val + 1
    a.get(ctx) * 3
  })
  let ctx = detached_ctx()
  assert_eq(c.get(ctx), 6)
  assert_eq(c.get(ctx), 6)
  assert_eq(runs.val, 1)
  a.set(5)
  assert_eq(c.get(ctx), 15)
  assert_eq(runs.val, 2)
}

///|
test "diamond dependency recomputes each node once" {
  let a = Signal::new(1)
  let rb = Ref(0)
  let rc = Ref(0)
  let rd = Ref(0)
  let b = Computed::new(fn(ctx) {
    rb.val = rb.val + 1
    a.get(ctx) * 2
  })
  let c = Computed::new(fn(ctx) {
    rc.val = rc.val + 1
    a.get(ctx) + 1
  })
  let d = Computed::new(fn(ctx) {
    rd.val = rd.val + 1
    b.get(ctx) + c.get(ctx)
  })
  let ctx = detached_ctx()
  assert_eq(d.get(ctx), 4) // b=2, c=2
  assert_eq((rb.val, rc.val, rd.val), (1, 1, 1))
  a.set(10)
  assert_eq(d.get(ctx), 31) // b=20, c=11
  assert_eq((rb.val, rc.val, rd.val), (2, 2, 2))
}

///|
test "batch coalesces element rebuilds into one" {
  let a = Signal::new(0)
  let b = Signal::new(0)
  let builds = Ref(0)
  let root = builder(fn(ctx) {
    builds.val = builds.val + 1
    text("\{a.get(ctx) + b.get(ctx)}")
  })
  let tester = WidgetTester::new(root)
  assert_eq(builds.val, 1)
  tester.tree.reactive.batch(fn() {
    a.set(1)
    a.set(2)
    b.set(3)
  })
  let _ = tester.pump_frame()
  assert_eq(builds.val, 2)
}

///|
test "effect reruns with cleanup and stops after disconnect" {
  let s = Signal::new(0)
  let runs = Ref(0)
  let cleanups = Ref(0)
  let conn = create_effect(fn(ctx) {
    runs.val = runs.val + 1
    let _ = s.get(ctx)
    fn() { cleanups.val = cleanups.val + 1 }
  })
  assert_eq(runs.val, 1)
  s.set(1)
  assert_eq(runs.val, 2)
  assert_eq(cleanups.val, 1)
  conn.disconnect()
  assert_eq(cleanups.val, 2)
  s.set(2)
  assert_eq(runs.val, 2)
}

///|
test "untrack reads without subscribing" {
  let s = Signal::new(0)
  let other = Signal::new(0)
  let ui = builder(fn(ctx) { text("v=\{s.get(ctx)}") })
  let tester = WidgetTester::new(ui)
  assert_eq(s.subscriber_count(), 1)
  let root_id = tester.tree.root.unwrap().id
  // Under untrack, a read recorded against a live element must not subscribe.
  tester.tree.reactive.untrack(fn() { tester.tree.track_signal(root_id, other) })
  assert_eq(other.subscriber_count(), 0)
  // Outside untrack the same read does subscribe.
  tester.tree.track_signal(root_id, other)
  assert_eq(other.subscriber_count(), 1)
}
