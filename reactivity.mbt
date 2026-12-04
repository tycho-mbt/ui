// Reactive engine v2: fine-grained Signal[T], memoized Computed[T], Effect,
// Qt-style Connection handles, and transactional batch()/untrack().
//
// Design notes (M1):
// - No process-global mutable state. Signal identity uses a per-signal `Ref`
//   token compared with `physical_equal`, so multiple UiTree instances never
//   share or pollute an id allocator.
// - Subscription bookkeeping stays per-Signal / per-Element: `Signal::get(ctx)`
//   records the read against the owning tree, which releases it on rebuild or
//   unmount (see element.mbt).
// - Computed[T] is truly memoized with a push-pull version check. Reads inside a
//   compute are flattened into the outer dependency set, so a diamond dependency
//   graph recomputes each node at most once per change.
// - batch() defers element dirty marks and effect re-runs until the outermost
//   transaction exits, coalescing repeated writes into a single rebuild.

///|
/// A per-signal identity token. Two signals are the same iff their tokens are
/// physically equal; this avoids any global id counter.
priv struct SignalSub {
  elem_id : Int32
  mut notify : (Int32) -> Unit
}

///|
priv struct Listener {
  token : Ref[Int32]
  slot : () -> Unit
}

///|
/// Qt-style explicit disconnect handle. Calling `disconnect` detaches the slot
/// exactly once; subsequent calls are no-ops.
pub struct Connection {
  priv mut active : Bool
  priv disconnect_fn : () -> Unit
}

///|
pub fn Connection::disconnect(self : Connection) -> Unit {
  if self.active {
    self.active = false
    (self.disconnect_fn)()
  }
}

///|
pub fn Connection::is_active(self : Connection) -> Bool {
  self.active
}

///|
/// A cleanup handle owned by an `ElementNode`. Running `drop` removes the element
/// from the signal's subscriber list; `token` lets rebuilds prune stale reads.
pub struct SignalAttachment {
  priv token : Ref[Int32]
  priv drop : () -> Unit
}

///|
fn SignalAttachment::matches(
  self : SignalAttachment,
  token : Ref[Int32],
) -> Bool {
  physical_equal(self.token, token)
}

///|
pub struct Signal[T] {
  priv token : Ref[Int32]
  priv mut version : Int32
  priv mut value : T
  priv subs : Array[SignalSub]
  priv listeners : Array[Listener]
}

///|
pub fn[T] Signal::new(initial : T) -> Signal[T] {
  { token: Ref(0), version: 0, value: initial, subs: [], listeners: [], }
}

///|
pub fn[T] Signal::token(self : Signal[T]) -> Ref[Int32] {
  self.token
}

///|
pub fn[T] Signal::version(self : Signal[T]) -> Int32 {
  self.version
}

///|
pub fn[T] Signal::peek(self : Signal[T]) -> T {
  self.value
}

///|
/// Reads the value and registers a dependency on the element described by `ctx`.
/// When a computed dependency sink is active on `ctx`, the read is also recorded
/// so the enclosing `Computed` can memoize against this signal's version.
pub fn[T] Signal::get(self : Signal[T], ctx : BuildContext) -> T {
  ctx.track(self)
  match ctx.dep_sink() {
    Some(sink) => sink.val.push(self.make_dep())
    None => ()
  }
  self.value
}

///|
fn[T] Signal::make_dep(self : Signal[T]) -> Dep {
  {
    token: self.token,
    last_version: self.version,
    version_of: fn() { self.version },
    attach: fn(c) { c.track(self) },
    connect: fn(cb) { self.connect(fn(_ : T) { cb() }) },
  }
}

///|
pub fn[T] Signal::subscribe_element(
  self : Signal[T],
  elem_id : Int32,
  notify : (Int32) -> Unit,
) -> Unit {
  if elem_id <= 0 {
    return
  }
  for sub in self.subs {
    if sub.elem_id == elem_id {
      sub.notify = notify
      return
    }
  }
  self.subs.push({ elem_id, notify, })
}

///|
pub fn[T] Signal::unsubscribe_element(
  self : Signal[T],
  elem_id : Int32,
) -> Unit {
  let mut i = 0
  while i < self.subs.length() {
    if self.subs[i].elem_id == elem_id {
      let _ = self.subs.remove(i)
    } else {
      i = i + 1
    }
  }
}

///|
/// Explicit subscription returning a disconnectable handle (replaces the old
/// fire-and-forget `on_change`).
pub fn[T] Signal::connect(self : Signal[T], slot : (T) -> Unit) -> Connection {
  let token : Ref[Int32] = Ref(0)
  let wrapped : () -> Unit = fn() { slot(self.value) }
  self.listeners.push({ token, slot: wrapped, })
  Connection::{
    active: true,
    disconnect_fn: fn() {
      let mut i = 0
      while i < self.listeners.length() {
        if physical_equal(self.listeners[i].token, token) {
          let _ = self.listeners.remove(i)
        } else {
          i = i + 1
        }
      }
    },
  }
}

///|
/// Backward-compatible listener registration (v0.11 `on_change`). The returned
/// connection is discarded; prefer `connect` for cancellable subscriptions.
pub fn[T] Signal::on_change(self : Signal[T], f : () -> Unit) -> Unit {
  let _ = self.connect(fn(_ : T) { f() })
}

///|
fn[T] Signal::notify_all(self : Signal[T]) -> Unit {
  for sub in self.subs {
    let notify = sub.notify
    notify(sub.elem_id)
  }
  for l in self.listeners {
    (l.slot)()
  }
}

///|
/// Force-write a new value and notify subscribers. Compatible with types that do
/// not implement `Eq` (keeps v0.11 behavior).
pub fn[T] Signal::set(self : Signal[T], value : T) -> Unit {
  self.value = value
  self.version = self.version + 1
  self.notify_all()
}

///|
/// Equality short-circuit: skip the write and notification when `next == value`.
/// Returns `true` when a change was published.
pub fn[T : Eq] Signal::set_eq(self : Signal[T], next : T) -> Bool {
  if self.value == next {
    return false
  }
  self.set(next)
  true
}

///|
pub fn[T] Signal::update(self : Signal[T], f : (T) -> T) -> Unit {
  self.set(f(self.value))
}

///|
pub fn[T] Signal::subscriber_count(self : Signal[T]) -> Int32 {
  self.subs.length()
}

///|
pub fn[T] Signal::listener_count(self : Signal[T]) -> Int32 {
  self.listeners.length()
}

///|
/// A flattened dependency edge: the source signal's identity, the version seen
/// at last compute, a version probe, an element re-attach thunk, and a connect
/// thunk used by effects.
priv struct Dep {
  token : Ref[Int32]
  mut last_version : Int32
  version_of : () -> Int32
  attach : (BuildContext) -> Unit
  connect : (() -> Unit) -> Connection
}

///|
fn contains_token(deps : Array[Dep], token : Ref[Int32]) -> Bool {
  for d in deps {
    if physical_equal(d.token, token) {
      return true
    }
  }
  false
}

///|
/// Memoized derived value. Recomputes only when an upstream signal version
/// changed AND the value is read. Nested computeds flatten their dependencies
/// into the outer set, solving the diamond problem with a single recompute.
pub struct Computed[T] {
  priv compute : (BuildContext) -> T
  priv mut cached : T?
  priv deps : Array[Dep]
}

///|
pub fn[T] Computed::new(compute : (BuildContext) -> T) -> Computed[T] {
  { compute, cached: None, deps: [], }
}

///|
fn propagate_dep(ctx : BuildContext, d : Dep) -> Unit {
  match ctx.dep_sink() {
    Some(sink) => if !contains_token(sink.val, d.token) { sink.val.push(d) }
    None => ()
  }
}

///|
pub fn[T] Computed::get(self : Computed[T], ctx : BuildContext) -> T {
  let mut fresh = self.cached is Some(_)
  if fresh {
    for d in self.deps {
      if (d.version_of)() != d.last_version {
        fresh = false
        break
      }
    }
  }
  if fresh {
    let v = self.cached.unwrap()
    for d in self.deps {
      (d.attach)(ctx)
      propagate_dep(ctx, d)
    }
    return v
  }
  let sink : Ref[Array[Dep]] = Ref([])
  let inner = ctx.with_dep_sink(sink)
  let v = (self.compute)(inner)
  self.deps.clear()
  for d in sink.val {
    if !contains_token(self.deps, d.token) {
      d.last_version = (d.version_of)()
      self.deps.push(d)
    }
  }
  self.cached = Some(v)
  for d in self.deps {
    propagate_dep(ctx, d)
  }
  v
}

///|
/// Reactive side effect. Tracks the signals read inside `f`, re-runs on change
/// (running the previous cleanup first), and returns a disconnect handle.
pub struct Effect {
  priv f : (BuildContext) -> () -> Unit
  priv runtime : ReactiveRuntime?
  priv deps : Array[Dep]
  priv connections : Array[Connection]
  priv mut cleanup : (() -> Unit)?
  priv mut running : Bool
  priv mut disposed : Bool
  priv mut queued : Bool
}

///|
fn Effect::run(self : Effect) -> Unit {
  if self.disposed || self.running {
    return
  }
  match self.runtime {
    Some(rt) =>
      if rt.batch_depth > 0 {
        if !self.queued {
          self.queued = true
          rt.pending_effects.push(self)
        }
        return
      }
    None => ()
  }
  self.queued = false
  self.running = true
  match self.cleanup {
    Some(c) => c()
    None => ()
  }
  self.cleanup = None
  for c in self.connections {
    c.disconnect()
  }
  self.connections.clear()
  self.deps.clear()
  let sink : Ref[Array[Dep]] = Ref([])
  let ctx : BuildContext = {
    elem_id: 0,
    theme_ref: ThemeData::dark(),
    tree: None,
    dep_sink: Some(sink),
  }
  let cl = (self.f)(ctx)
  self.cleanup = Some(cl)
  for d in sink.val {
    if !contains_token(self.deps, d.token) {
      self.deps.push(d)
      let conn = (d.connect)(fn() { self.run() })
      self.connections.push(conn)
    }
  }
  self.running = false
}

///|
fn Effect::dispose(self : Effect) -> Unit {
  if self.disposed {
    return
  }
  self.disposed = true
  for c in self.connections {
    c.disconnect()
  }
  self.connections.clear()
  match self.cleanup {
    Some(c) => c()
    None => ()
  }
  self.cleanup = None
}

///|
/// Per-UiTree reactive runtime: transaction depth, untrack flag, and the deferred
/// mark / effect queues flushed when the outermost batch exits.
pub struct ReactiveRuntime {
  priv mut batch_depth : Int32
  priv mut untracked : Bool
  priv pending_marks : Array[Int32]
  priv pending_effects : Array[Effect]
  priv mut mark_sink : ((Int32) -> Unit)?
}

///|
pub fn ReactiveRuntime::new() -> ReactiveRuntime {
  {
    batch_depth: 0,
    untracked: false,
    pending_marks: [],
    pending_effects: [],
    mark_sink: None,
  }
}

///|
pub fn ReactiveRuntime::set_mark_sink(
  self : ReactiveRuntime,
  sink : (Int32) -> Unit,
) -> Unit {
  self.mark_sink = Some(sink)
}

///|
/// Route an element dirty notification through the runtime so it is deferred
/// inside a batch.
pub fn ReactiveRuntime::notify(self : ReactiveRuntime, elem_id : Int32) -> Unit {
  if self.batch_depth > 0 {
    self.pending_marks.push(elem_id)
  } else {
    match self.mark_sink {
      Some(f) => f(elem_id)
      None => ()
    }
  }
}

///|
fn ReactiveRuntime::flush_pending(self : ReactiveRuntime) -> Unit {
  for id in self.pending_marks {
    match self.mark_sink {
      Some(f) => f(id)
      None => ()
    }
  }
  self.pending_marks.clear()
  let effects : Array[Effect] = []
  for e in self.pending_effects {
    effects.push(e)
  }
  self.pending_effects.clear()
  for e in effects {
    e.run()
  }
}

///|
/// Transactional batch: coalesce multiple signal writes into one notification
/// flush at the outermost exit.
pub fn[R] ReactiveRuntime::batch(self : ReactiveRuntime, f : () -> R) -> R {
  self.batch_depth = self.batch_depth + 1
  let r = f()
  self.batch_depth = self.batch_depth - 1
  if self.batch_depth == 0 {
    self.flush_pending()
  }
  r
}

///|
/// Run `f` without recording signal dependencies (read snapshots without
/// establishing subscriptions).
pub fn[R] ReactiveRuntime::untrack(self : ReactiveRuntime, f : () -> R) -> R {
  let prev = self.untracked
  self.untracked = true
  let r = f()
  self.untracked = prev
  r
}

///|
pub fn ReactiveRuntime::is_untracked(self : ReactiveRuntime) -> Bool {
  self.untracked
}

///|
pub fn ReactiveRuntime::create_effect(
  self : ReactiveRuntime,
  f : (BuildContext) -> () -> Unit,
) -> Connection {
  let eff : Effect = {
    f,
    runtime: Some(self),
    deps: [],
    connections: [],
    cleanup: None,
    running: false,
    disposed: false,
    queued: false,
  }
  eff.run()
  Connection::{ active: true, disconnect_fn: fn() { eff.dispose() }, }
}

///|
/// Standalone effect (no owning runtime); re-runs synchronously on change.
pub fn create_effect(f : (BuildContext) -> () -> Unit) -> Connection {
  let eff : Effect = {
    f,
    runtime: None,
    deps: [],
    connections: [],
    cleanup: None,
    running: false,
    disposed: false,
    queued: false,
  }
  eff.run()
  Connection::{ active: true, disconnect_fn: fn() { eff.dispose() }, }
}
