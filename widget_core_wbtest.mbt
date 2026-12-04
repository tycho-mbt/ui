// Whitebox tests for the open three-tree protocol: StatefulWidget lifecycle,
// state retention across parent rebuilds, GlobalKey cross-parent moves,
// InheritedWidget precise notification, and custom RenderObject layout.

///|
priv struct LifecycleState {
  init_calls : Ref[Int]
  update_calls : Ref[Int]
  deps_calls : Ref[Int]
  dispose_calls : Ref[Int]
  counter : Int
}

///|
impl State for LifecycleState with init_state(self, _ctx) {
  self.init_calls.val = self.init_calls.val + 1
}

///|
impl State for LifecycleState with did_update_widget(self, _ctx, _old) {
  self.update_calls.val = self.update_calls.val + 1
}

///|
impl State for LifecycleState with did_change_dependencies(self, _ctx) {
  self.deps_calls.val = self.deps_calls.val + 1
}

///|
impl State for LifecycleState with build(self, _ctx) {
  text("counter=\{self.counter}")
}

///|
impl State for LifecycleState with dispose(self) {
  self.dispose_calls.val = self.dispose_calls.val + 1
}

///|
test "stateful widget lifecycle order and counts" {
  let init = Ref(0)
  let upd = Ref(0)
  let disp = Ref(0)
  let show = Signal::new(true)
  let mk = fn() -> &State {
    LifecycleState::{
      init_calls: init,
      update_calls: upd,
      deps_calls: Ref(0),
      dispose_calls: disp,
      counter: 7,
    }
  }
  let root = builder(fn(ctx) {
    if show.get(ctx) {
      stateful_widget(type_id=9001, mk)
    } else {
      sized_box()
    }
  })
  let tester = WidgetTester::new(root)
  assert_eq(init.val, 1)
  assert_eq(disp.val, 0)
  // Parent rebuild with the child still present -> did_update_widget, no re-init.
  show.set(true)
  let _ = tester.pump_frame()
  assert_eq(init.val, 1)
  // Unmount -> dispose exactly once.
  show.set(false)
  let _ = tester.pump_frame()
  assert_eq(disp.val, 1)
}

///|
priv struct HoverState {
  hovered : Signal[Bool]
  builds : Ref[Int]
}

///|
impl State for HoverState with init_state(_self, _ctx) {
  ()
}

///|
impl State for HoverState with did_update_widget(_self, _ctx, _old) {
  ()
}

///|
impl State for HoverState with did_change_dependencies(_self, _ctx) {
  ()
}

///|
impl State for HoverState with build(self, ctx) {
  self.builds.val = self.builds.val + 1
  let h = self.hovered.get(ctx)
  text(if h { "hot" } else { "cold" })
}

///|
impl State for HoverState with dispose(_self) {
  ()
}

///|
test "child state survives parent rebuilds" {
  let tick = Signal::new(0)
  let hover_ref : Ref[Signal[Bool]?] = Ref(None)
  let root = builder(fn(ctx) {
    let _ = tick.get(ctx)
    stateful_widget(
      type_id=9002,
      fn() -> &State {
        let h = Signal::new(false)
        hover_ref.val = Some(h)
        HoverState::{ hovered: h, builds: Ref(0) }
      },
    )
  })
  let tester = WidgetTester::new(root)
  let h = hover_ref.val.unwrap()
  h.set(true)
  let _ = tester.pump_frame()
  // Force several parent rebuilds; the hosted hover signal must persist.
  tick.set(1)
  let _ = tester.pump_frame()
  tick.set(2)
  let _ = tester.pump_frame()
  assert_true(h.peek())
  assert_eq(h.subscriber_count(), 1)
}

///|
test "global key moves state between parents without re-init" {
  let init = Ref(0)
  let gk = GlobalKey::new()
  let branch = Signal::new(true)
  let mk = fn() -> &State {
    LifecycleState::{
      init_calls: init,
      update_calls: Ref(0),
      deps_calls: Ref(0),
      dispose_calls: Ref(0),
      counter: 42,
    }
  }
  let child = stateful_widget(key=gk.key(), type_id=9003, mk)
  let root = builder(fn(ctx) {
    if branch.get(ctx) {
      column([child, text("A")])
    } else {
      row([text("B"), child])
    }
  })
  let tester = WidgetTester::new(root)
  assert_eq(init.val, 1)
  branch.set(false)
  let _ = tester.pump_frame()
  // Moved across parents via GlobalKey: State preserved, no re-init.
  assert_eq(init.val, 1)
}

///|
priv struct DepState {
  deps_calls : Ref[Int]
  tid : TypeId
  depend : Bool
}

///|
impl State for DepState with init_state(_self, _ctx) {
  ()
}

///|
impl State for DepState with did_update_widget(_self, _ctx, _old) {
  ()
}

///|
impl State for DepState with did_change_dependencies(self, _ctx) {
  self.deps_calls.val = self.deps_calls.val + 1
}

///|
impl State for DepState with build(self, ctx) {
  if self.depend {
    ctx.depend_on_inherited(self.tid)
  }
  text("leaf")
}

///|
impl State for DepState with dispose(_self) {
  ()
}

///|
test "inherited widget notifies only dependents" {
  let tid : TypeId = { id: 9004 }
  let dep_calls = Ref(0)
  let sib_calls = Ref(0)
  let dep_leaf = stateful_widget(
    type_id=9014,
    fn() -> &State { DepState::{ deps_calls: dep_calls, tid, depend: true } },
  )
  let sib_leaf = stateful_widget(
    type_id=9015,
    fn() -> &State { DepState::{ deps_calls: sib_calls, tid, depend: false } },
  )
  let old_w = inherited_widget(type_id=tid.id, column([dep_leaf, sib_leaf]))
  let tester = WidgetTester::new(old_w)
  let inh = tester.tree.root.unwrap()
  let _ = tester.pump_frame()
  assert_eq(dep_calls.val, 0)
  assert_eq(sib_calls.val, 0)
  // Simulate an inherited update: only the registered dependent is notified.
  let new_w = inherited_widget(type_id=tid.id, column([dep_leaf, sib_leaf]))
  match (inh.widget.kind, new_w.kind) {
    (Custom(old_impl), Custom(new_impl)) =>
      tester.tree.update_custom(inh, old_impl, new_impl)
    _ => assert_true(false)
  }
  assert_eq(dep_calls.val, 1)
  assert_eq(sib_calls.val, 0)
}

///|
priv struct FixedBox {
  w : Float
  h : Float
}

///|
impl RenderObject for FixedBox with perform_layout(self, constraints, _children) {
  constraints.constrain(@t2d.Size::new(self.w, self.h))
}

///|
impl RenderObject for FixedBox with paint(self, canvas, _children) {
  canvas.draw_rect(
    @t2d.Rect::new((0.0 : Float), (0.0 : Float), self.w, self.h),
    @t2d.Paint::fill(@t2d.Color::white()),
  )
}

///|
impl RenderObject for FixedBox with hit_test(_self, _pos, _out, _children) {
  true
}

///|
test "custom render object widget lays out through the open protocol" {
  let root = center(
    render_object_widget(
      type_id=9005,
      [],
      fn(_ctx) { FixedBox::{ w: (120.0 : Float), h: (50.0 : Float) } },
    ),
  )
  let tester = WidgetTester::new(root, width=(400.0 : Float), height=(300.0 : Float))
  let rn = tester.tree.render_root().unwrap()
  // The custom box is laid out under loose constraints from the Align parent.
  assert_eq(rn.children[0].size, @t2d.Size::new((120.0 : Float), (50.0 : Float)))
}