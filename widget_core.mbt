// Open Widget protocol (M1). Replaces the closed `WidgetKind`-only extension
// model with a Trait-driven three-tree protocol while keeping the built-in
// functional constructors as a fast path.
//
// MoonBit engineering notes:
// - MoonBit traits have no associated types, so `StatefulWidget::create_state`
//   returns a `&State` trait object instead of `Self::StateType`.
// - Trait objects cannot be downcast, so the element core dispatches on a
//   `WidgetCategory` tag exposed by the unified `WidgetImpl` trait rather than
//   probing concrete types. The four category traits below are ergonomic
//   surfaces; each is adapted into `WidgetImpl`.

///|
/// Stable type identity used by the diff to decide whether an element can be
/// reused for a new widget.
#derive(Eq, Hash, Debug)
pub(all) struct TypeId {
  id : Int
}

///|
pub(all) enum WidgetCategory {
  Component
  Stateful
  Inherited
  RenderObject
}

///|
/// Element-hosted state with a Flutter-style lifecycle. Only `build` is required
/// in spirit; the other hooks default to no-ops via `FnState` / `StateBase`.
pub trait State {
  init_state(Self, BuildContext) -> Unit
  did_update_widget(Self, BuildContext, &WidgetImpl) -> Unit
  did_change_dependencies(Self, BuildContext) -> Unit
  build(Self, BuildContext) -> Widget
  dispose(Self) -> Unit
}

///|
/// A no-op state base providing default lifecycle hooks; embed it and override
/// `build` (and any hook) by implementing `State` on your own struct.
pub struct StateBase {
  priv build_fn : (BuildContext) -> Widget
}

///|
pub fn StateBase::new(build_fn : (BuildContext) -> Widget) -> StateBase {
  { build_fn }
}

///|
impl State for StateBase with init_state(_self, _ctx) {
  ()
}

///|
impl State for StateBase with did_update_widget(_self, _ctx, _old) {
  ()
}

///|
impl State for StateBase with did_change_dependencies(_self, _ctx) {
  ()
}

///|
impl State for StateBase with build(self, ctx) {
  (self.build_fn)(ctx)
}

///|
impl State for StateBase with dispose(_self) {
  ()
}

///|
/// Unified open widget protocol consumed by the element core.
pub trait WidgetImpl {
  type_id(Self) -> TypeId
  key(Self) -> Key?
  category(Self) -> WidgetCategory
  build(Self, BuildContext) -> Widget
  create_state(Self) -> &State?
  update_should_notify(Self, &WidgetImpl) -> Bool
  create_render_object(Self, BuildContext) -> &RenderObject?
  update_render_object(Self, BuildContext, &RenderObject) -> Unit
  did_unmount_render_object(Self, &RenderObject) -> Unit
  render_children(Self) -> Array[Widget]
}

///|
/// Closure-backed adapter implementing `WidgetImpl` for the convenience
/// constructors below.
priv struct ClosureWidget {
  tid : TypeId
  k : Key?
  cat : WidgetCategory
  build_fn : (BuildContext) -> Widget
  create_state_fn : () -> &State?
  should_notify_fn : (&WidgetImpl) -> Bool
  create_ro_fn : (BuildContext) -> &RenderObject?
  update_ro_fn : (BuildContext, &RenderObject) -> Unit
  unmount_ro_fn : (&RenderObject) -> Unit
  children_fn : () -> Array[Widget]
}

///|
impl WidgetImpl for ClosureWidget with type_id(self) {
  self.tid
}

///|
impl WidgetImpl for ClosureWidget with key(self) {
  self.k
}

///|
impl WidgetImpl for ClosureWidget with category(self) {
  self.cat
}

///|
impl WidgetImpl for ClosureWidget with build(self, ctx) {
  (self.build_fn)(ctx)
}

///|
impl WidgetImpl for ClosureWidget with create_state(self) {
  (self.create_state_fn)()
}

///|
impl WidgetImpl for ClosureWidget with update_should_notify(self, old) {
  (self.should_notify_fn)(old)
}

///|
impl WidgetImpl for ClosureWidget with create_render_object(self, ctx) {
  (self.create_ro_fn)(ctx)
}

///|
impl WidgetImpl for ClosureWidget with update_render_object(self, ctx, ro) {
  (self.update_ro_fn)(ctx, ro)
}

///|
impl WidgetImpl for ClosureWidget with did_unmount_render_object(self, ro) {
  (self.unmount_ro_fn)(ro)
}

///|
impl WidgetImpl for ClosureWidget with render_children(self) {
  (self.children_fn)()
}

///|
fn stub_build(_ctx : BuildContext) -> Widget {
  sized_box()
}

///|
fn no_state() -> &State? {
  None
}

///|
fn always_notify(_old : &WidgetImpl) -> Bool {
  true
}

///|
fn no_render(_ctx : BuildContext) -> &RenderObject? {
  None
}

///|
fn no_update_ro(_ctx : BuildContext, _ro : &RenderObject) -> Unit {
  ()
}

///|
fn no_unmount_ro(_ro : &RenderObject) -> Unit {
  ()
}

///|
fn no_children() -> Array[Widget] {
  []
}

///|
fn closure_widget(
  key : Key?,
  type_id : Int,
  cat : WidgetCategory,
  build_fn : (BuildContext) -> Widget,
  create_state_fn : () -> &State?,
  should_notify_fn : (&WidgetImpl) -> Bool,
  create_ro_fn : (BuildContext) -> &RenderObject?,
  update_ro_fn : (BuildContext, &RenderObject) -> Unit,
  unmount_ro_fn : (&RenderObject) -> Unit,
  children_fn : () -> Array[Widget],
) -> Widget {
  let wimpl : ClosureWidget = {
    tid: { id: type_id },
    k: key,
    cat,
    build_fn,
    create_state_fn,
    should_notify_fn,
    create_ro_fn,
    update_ro_fn,
    unmount_ro_fn,
    children_fn,
  }
  { key, kind: WidgetKind::Custom(wimpl) }
}

///|
/// Wrap any `WidgetImpl` as a declarative `Widget`.
pub fn custom_widget(wimpl : &WidgetImpl) -> Widget {
  { key: wimpl.key(), kind: WidgetKind::Custom(wimpl) }
}

///|
/// A stateless component: rebuilds purely from its inputs and context.
pub fn stateless_widget(
  key? : Key,
  type_id~ : Int,
  build : (BuildContext) -> Widget,
) -> Widget {
  closure_widget(
    key, type_id, WidgetCategory::Component, build, no_state, always_notify,
    no_render, no_update_ro, no_unmount_ro, no_children,
  )
}

///|
/// A stateful component hosting an element-managed `State` that survives parent
/// rebuilds and is disposed on unmount.
pub fn stateful_widget(
  key? : Key,
  type_id~ : Int,
  create_state : () -> &State,
) -> Widget {
  closure_widget(
    key, type_id, WidgetCategory::Stateful, stub_build,
    fn() { Some(create_state()) },
    always_notify, no_render, no_update_ro, no_unmount_ro, no_children,
  )
}

///|
/// An inherited widget injecting context into descendants. `should_notify`
/// decides whether dependents rebuild when the widget updates.
pub fn inherited_widget(
  key? : Key,
  type_id~ : Int,
  child : Widget,
  should_notify? : (&WidgetImpl) -> Bool = always_notify,
) -> Widget {
  closure_widget(
    key, type_id, WidgetCategory::Inherited, fn(_ctx) { child }, no_state,
    should_notify, no_render, no_update_ro, no_unmount_ro, no_children,
  )
}

///|
/// A render-object widget driving a custom `RenderObject` with explicit children.
pub fn render_object_widget(
  key? : Key,
  type_id~ : Int,
  children : Array[Widget],
  create : (BuildContext) -> &RenderObject,
  update? : (BuildContext, &RenderObject) -> Unit = no_update_ro,
  unmount? : (&RenderObject) -> Unit = no_unmount_ro,
) -> Widget {
  closure_widget(
    key, type_id, WidgetCategory::RenderObject, stub_build, no_state,
    always_notify, fn(ctx) { Some(create(ctx)) }, update, unmount,
    fn() { children },
  )
}

///|
/// Ergonomic category trait for struct-based stateless components.
pub trait StatelessWidget {
  type_id(Self) -> TypeId
  key(Self) -> Key?
  build(Self, BuildContext) -> Widget
}

///|
priv struct StatelessAdapter[T] {
  inner : T
}

///|
impl[T : StatelessWidget] WidgetImpl for StatelessAdapter[T] with type_id(self) {
  self.inner.type_id()
}

///|
impl[T : StatelessWidget] WidgetImpl for StatelessAdapter[T] with key(self) {
  self.inner.key()
}

///|
impl[T : StatelessWidget] WidgetImpl for StatelessAdapter[T] with category(_self) {
  WidgetCategory::Component
}

///|
impl[T : StatelessWidget] WidgetImpl for StatelessAdapter[T] with build(self, ctx) {
  self.inner.build(ctx)
}

///|
impl[T : StatelessWidget] WidgetImpl for StatelessAdapter[T] with create_state(_self) {
  None
}

///|
impl[T : StatelessWidget] WidgetImpl for StatelessAdapter[T] with update_should_notify(_self, _old) {
  true
}

///|
impl[T : StatelessWidget] WidgetImpl for StatelessAdapter[T] with create_render_object(_self, _ctx) {
  None
}

///|
impl[T : StatelessWidget] WidgetImpl for StatelessAdapter[T] with update_render_object(_self, _ctx, _ro) {
  ()
}

///|
impl[T : StatelessWidget] WidgetImpl for StatelessAdapter[T] with did_unmount_render_object(_self, _ro) {
  ()
}

///|
impl[T : StatelessWidget] WidgetImpl for StatelessAdapter[T] with render_children(_self) {
  []
}

///|
pub fn[T : StatelessWidget] widget_of_stateless(inner : T) -> Widget {
  custom_widget(StatelessAdapter::{ inner })
}

///|
/// Ergonomic category trait for struct-based stateful components.
pub trait StatefulWidget {
  type_id(Self) -> TypeId
  key(Self) -> Key?
  create_state(Self) -> &State
}

///|
priv struct StatefulAdapter[T] {
  inner : T
}

///|
impl[T : StatefulWidget] WidgetImpl for StatefulAdapter[T] with type_id(self) {
  self.inner.type_id()
}

///|
impl[T : StatefulWidget] WidgetImpl for StatefulAdapter[T] with key(self) {
  self.inner.key()
}

///|
impl[T : StatefulWidget] WidgetImpl for StatefulAdapter[T] with category(_self) {
  WidgetCategory::Stateful
}

///|
impl[T : StatefulWidget] WidgetImpl for StatefulAdapter[T] with build(_self, _ctx) {
  sized_box()
}

///|
impl[T : StatefulWidget] WidgetImpl for StatefulAdapter[T] with create_state(self) {
  Some(self.inner.create_state())
}

///|
impl[T : StatefulWidget] WidgetImpl for StatefulAdapter[T] with update_should_notify(_self, _old) {
  true
}

///|
impl[T : StatefulWidget] WidgetImpl for StatefulAdapter[T] with create_render_object(_self, _ctx) {
  None
}

///|
impl[T : StatefulWidget] WidgetImpl for StatefulAdapter[T] with update_render_object(_self, _ctx, _ro) {
  ()
}

///|
impl[T : StatefulWidget] WidgetImpl for StatefulAdapter[T] with did_unmount_render_object(_self, _ro) {
  ()
}

///|
impl[T : StatefulWidget] WidgetImpl for StatefulAdapter[T] with render_children(_self) {
  []
}

///|
pub fn[T : StatefulWidget] widget_of_stateful(inner : T) -> Widget {
  custom_widget(StatefulAdapter::{ inner })
}