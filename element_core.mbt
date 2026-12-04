// Open-protocol element core (M1): custom widget lifecycle (StatefulWidget /
// InheritedWidget / RenderObjectWidget), element-managed hook slots, O(1)
// inherited lookup with precise dependent notification, and an O(N) keyed child
// diff with GlobalKey reuse.
//
// MoonBit engineering note on hooks: MoonBit trait objects cannot be downcast and
// there is no `Any`, so a heterogeneous slot cannot hand back an arbitrary
// `Signal[T]`. Concrete-return hooks (`use_animation_controller`, `use_effect`)
// retrieve their value through non-generic trait accessors and are disposed
// deterministically on unmount. Generic value state is hosted via `StatefulWidget`
// (a concrete `State` impl knows its own signal type), which is the primary M1
// mechanism for preserving state across parent rebuilds.

///|
/// A type-erased hook value. Non-generic accessors let concrete-return hooks
/// retrieve their value without a downcast (which MoonBit does not support).
priv trait HookValue {
  dispose_hook(Self) -> Unit
  as_animation(Self) -> AnimationController?
  as_effect(Self) -> Connection?
  as_bool_signal(Self) -> Signal[Bool]?
  as_float_signal(Self) -> Signal[Float]?
  as_padding_anim(Self) -> PaddingAnimState?
  as_container_anim(Self) -> ContainerAnimState?
}

///|
priv struct AnimationHook {
  ctrl : AnimationController
  scheduler : SchedulerBinding?
}

///|
impl HookValue for AnimationHook with dispose_hook(self) {
  match self.scheduler {
    Some(s) => s.detach_controller(self.ctrl)
    None => ()
  }
}

///|
impl HookValue for AnimationHook with as_animation(self) {
  Some(self.ctrl)
}

///|
impl HookValue for AnimationHook with as_effect(_self) {
  None
}

///|
impl HookValue for AnimationHook with as_bool_signal(_self) {
  None
}

///|
impl HookValue for AnimationHook with as_float_signal(_self) {
  None
}

///|
impl HookValue for AnimationHook with as_padding_anim(_self) {
  None
}

///|
impl HookValue for AnimationHook with as_container_anim(_self) {
  None
}

///|
priv struct EffectHook {
  conn : Connection
}

///|
impl HookValue for EffectHook with dispose_hook(self) {
  self.conn.disconnect()
}

///|
impl HookValue for EffectHook with as_animation(_self) {
  None
}

///|
impl HookValue for EffectHook with as_effect(self) {
  Some(self.conn)
}

///|
impl HookValue for EffectHook with as_bool_signal(_self) {
  None
}

///|
impl HookValue for EffectHook with as_float_signal(_self) {
  None
}

///|
impl HookValue for EffectHook with as_padding_anim(_self) {
  None
}

///|
impl HookValue for EffectHook with as_container_anim(_self) {
  None
}

///|
priv struct BoolSignalHook {
  sig : Signal[Bool]
}

///|
impl HookValue for BoolSignalHook with dispose_hook(_self) {
  ()
}

///|
impl HookValue for BoolSignalHook with as_animation(_self) {
  None
}

///|
impl HookValue for BoolSignalHook with as_effect(_self) {
  None
}

///|
impl HookValue for BoolSignalHook with as_bool_signal(self) {
  Some(self.sig)
}

///|
impl HookValue for BoolSignalHook with as_float_signal(_self) {
  None
}

///|
impl HookValue for BoolSignalHook with as_padding_anim(_self) {
  None
}

///|
impl HookValue for BoolSignalHook with as_container_anim(_self) {
  None
}

///|
priv struct FloatSignalHook {
  sig : Signal[Float]
}

///|
impl HookValue for FloatSignalHook with dispose_hook(_self) {
  ()
}

///|
impl HookValue for FloatSignalHook with as_animation(_self) {
  None
}

///|
impl HookValue for FloatSignalHook with as_effect(_self) {
  None
}

///|
impl HookValue for FloatSignalHook with as_bool_signal(_self) {
  None
}

///|
impl HookValue for FloatSignalHook with as_float_signal(self) {
  Some(self.sig)
}

///|
impl HookValue for FloatSignalHook with as_padding_anim(_self) {
  None
}

///|
impl HookValue for FloatSignalHook with as_container_anim(_self) {
  None
}

///|
priv struct StateSlot {
  mut value : &HookValue
}

///|
fn StateSlot::dispose(self : StateSlot) -> Unit {
  self.value.dispose_hook()
}

///|
fn ElementNode::next_slot(self : ElementNode) -> Int {
  let idx = self.slot_cursor
  self.slot_cursor = idx + 1
  idx
}

///|
fn ElementNode::slot_at(self : ElementNode, idx : Int) -> StateSlot? {
  if idx < self.state_slots.length() {
    Some(self.state_slots[idx])
  } else {
    None
  }
}

///|
/// Element-managed AnimationController bound to the owning tree's scheduler and
/// disposed on unmount (replaces the leaky global `g_implicit_controllers`).
pub fn BuildContext::use_animation_controller(
  self : BuildContext,
  initial? : Float = (0.0 : Float),
  duration_sec? : Double = 0.25,
  curve? : Curve = Curve::EaseOut,
) -> AnimationController {
  let elem = match self.tree {
    Some(t) => t.by_id.get(self.elem_id)
    None => None
  }
  match elem {
    None => AnimationController::new(initial~, duration_sec~, curve~)
    Some(e) => {
      let idx = e.next_slot()
      match e.slot_at(idx) {
        Some(slot) =>
          match slot.value.as_animation() {
            Some(ctrl) => ctrl
            None => AnimationController::new(initial~, duration_sec~, curve~)
          }
        None => {
          let ctrl = AnimationController::new(initial~, duration_sec~, curve~)
          let sched = match self.tree {
            Some(t) => Some(t.scheduler)
            None => None
          }
          e.state_slots.push({ value: AnimationHook::{ ctrl, scheduler: sched } })
          match sched {
            Some(s) => s.attach_controller(ctrl)
            None => ()
          }
          ctrl
        }
      }
    }
  }
}

///|
/// Element-managed reactive effect; disconnected automatically on unmount.
pub fn BuildContext::use_effect(
  self : BuildContext,
  f : (BuildContext) -> () -> Unit,
) -> Connection {
  let elem = match self.tree {
    Some(t) => t.by_id.get(self.elem_id)
    None => None
  }
  match elem {
    None => create_effect(f)
    Some(e) => {
      let idx = e.next_slot()
      match e.slot_at(idx) {
        Some(slot) =>
          match slot.value.as_effect() {
            Some(conn) => conn
            None => create_effect(f)
          }
        None => {
          let conn = match self.tree {
            Some(t) => t.reactive.create_effect(f)
            None => create_effect(f)
          }
          e.state_slots.push({ value: EffectHook::{ conn } })
          conn
        }
      }
    }
  }
}

///|
fn dispose_slots(e : ElementNode) -> Unit {
  for slot in e.state_slots {
    slot.dispose()
  }
  e.state_slots.clear()
  e.slot_cursor = 0
}

///|
/// Element-managed Bool signal preserved across parent rebuilds (e.g. hover).
/// This is the concrete-typed form of `use_signal` for the common Bool case.
pub fn BuildContext::use_signal_bool(
  self : BuildContext,
  initial? : Bool = false,
) -> Signal[Bool] {
  let elem = match self.tree {
    Some(t) => t.by_id.get(self.elem_id)
    None => None
  }
  match elem {
    None => Signal::new(initial)
    Some(e) => {
      let idx = e.next_slot()
      match e.slot_at(idx) {
        Some(slot) =>
          match slot.value.as_bool_signal() {
            Some(s) => s
            None => {
              let s = Signal::new(initial)
              slot.value = BoolSignalHook::{ sig: s }
              s
            }
          }
        None => {
          let s = Signal::new(initial)
          e.state_slots.push({ value: BoolSignalHook::{ sig: s } })
          s
        }
      }
    }
  }
}

///|
/// Element-managed Float signal preserved across parent rebuilds.
pub fn BuildContext::use_signal_float(
  self : BuildContext,
  initial? : Float = (0.0 : Float),
) -> Signal[Float] {
  let elem = match self.tree {
    Some(t) => t.by_id.get(self.elem_id)
    None => None
  }
  match elem {
    None => Signal::new(initial)
    Some(e) => {
      let idx = e.next_slot()
      match e.slot_at(idx) {
        Some(slot) =>
          match slot.value.as_float_signal() {
            Some(s) => s
            None => {
              let s = Signal::new(initial)
              slot.value = FloatSignalHook::{ sig: s }
              s
            }
          }
        None => {
          let s = Signal::new(initial)
          e.state_slots.push({ value: FloatSignalHook::{ sig: s } })
          s
        }
      }
    }
  }
}

///|
/// Persistent interpolation endpoints for animated_padding.
pub(all) struct PaddingAnimState {
  mut from_p : EdgeInsets
  mut to_p : EdgeInsets
}

///|
/// Persistent interpolation endpoints for animated_container.
pub(all) struct ContainerAnimState {
  mut from_w : Float?
  mut to_w : Float?
  mut from_h : Float?
  mut to_h : Float?
  mut from_c : @t2d.Color?
  mut to_c : @t2d.Color?
  mut from_r : Float
  mut to_r : Float
}

///|
priv struct PaddingAnimHook {
  state : PaddingAnimState
}

///|
impl HookValue for PaddingAnimHook with dispose_hook(_self) {
  ()
}

///|
impl HookValue for PaddingAnimHook with as_animation(_self) {
  None
}

///|
impl HookValue for PaddingAnimHook with as_effect(_self) {
  None
}

///|
impl HookValue for PaddingAnimHook with as_bool_signal(_self) {
  None
}

///|
impl HookValue for PaddingAnimHook with as_float_signal(_self) {
  None
}

///|
impl HookValue for PaddingAnimHook with as_padding_anim(self) {
  Some(self.state)
}

///|
impl HookValue for PaddingAnimHook with as_container_anim(_self) {
  None
}

///|
priv struct ContainerAnimHook {
  state : ContainerAnimState
}

///|
impl HookValue for ContainerAnimHook with dispose_hook(_self) {
  ()
}

///|
impl HookValue for ContainerAnimHook with as_animation(_self) {
  None
}

///|
impl HookValue for ContainerAnimHook with as_effect(_self) {
  None
}

///|
impl HookValue for ContainerAnimHook with as_bool_signal(_self) {
  None
}

///|
impl HookValue for ContainerAnimHook with as_float_signal(_self) {
  None
}

///|
impl HookValue for ContainerAnimHook with as_padding_anim(_self) {
  None
}

///|
impl HookValue for ContainerAnimHook with as_container_anim(self) {
  Some(self.state)
}

///|
/// Element-managed padding interpolation state (preserved across rebuilds).
pub fn BuildContext::use_padding_anim(
  self : BuildContext,
  initial : EdgeInsets,
) -> PaddingAnimState {
  let elem = match self.tree {
    Some(t) => t.by_id.get(self.elem_id)
    None => None
  }
  match elem {
    None => { from_p: initial, to_p: initial }
    Some(e) => {
      let idx = e.next_slot()
      match e.slot_at(idx) {
        Some(slot) =>
          match slot.value.as_padding_anim() {
            Some(s) => s
            None => {
              let s : PaddingAnimState = { from_p: initial, to_p: initial }
              slot.value = PaddingAnimHook::{ state: s }
              s
            }
          }
        None => {
          let s : PaddingAnimState = { from_p: initial, to_p: initial }
          e.state_slots.push({ value: PaddingAnimHook::{ state: s } })
          s
        }
      }
    }
  }
}

///|
/// Element-managed container interpolation state (preserved across rebuilds).
pub fn BuildContext::use_container_anim(
  self : BuildContext,
  width : Float?,
  height : Float?,
  color : @t2d.Color?,
  radius : Float,
) -> ContainerAnimState {
  let elem = match self.tree {
    Some(t) => t.by_id.get(self.elem_id)
    None => None
  }
  let mk = fn() -> ContainerAnimState {
    {
      from_w: width,
      to_w: width,
      from_h: height,
      to_h: height,
      from_c: color,
      to_c: color,
      from_r: radius,
      to_r: radius,
    }
  }
  match elem {
    None => mk()
    Some(e) => {
      let idx = e.next_slot()
      match e.slot_at(idx) {
        Some(slot) =>
          match slot.value.as_container_anim() {
            Some(s) => s
            None => {
              let s = mk()
              slot.value = ContainerAnimHook::{ state: s }
              s
            }
          }
        None => {
          let s = mk()
          e.state_slots.push({ value: ContainerAnimHook::{ state: s } })
          s
        }
      }
    }
  }
}

///|
/// Register a dependent against the nearest inherited ancestor of `type_id`.
pub fn BuildContext::depend_on_inherited(
  self : BuildContext,
  type_id : TypeId,
) -> Unit {
  match self.tree {
    Some(t) =>
      match t.by_id.get(self.elem_id) {
        Some(e) =>
          match e.inherited_map.get(type_id) {
            Some(ancestor) => {
              let mut found = false
              for d in ancestor.dependents {
                if d.id == e.id {
                  found = true
                  break
                }
              }
              if !found {
                ancestor.dependents.push(e)
                e.inherited_deps.push(ancestor)
              }
            }
            None => ()
          }
        None => ()
      }
    None => ()
  }
}

///|
fn inherited_map_for(parent : ElementNode?) -> Map[TypeId, ElementNode] {
  match parent {
    Some(p) => p.inherited_map
    None => Map::new()
  }
}

///|
/// Mount-time setup for a custom (open-protocol) widget.
fn UiTree::mount_custom(
  self : UiTree,
  e : ElementNode,
  wimpl : &WidgetImpl,
  theme : ThemeData,
) -> Unit {
  match wimpl.category() {
    WidgetCategory::Stateful =>
      match wimpl.create_state() {
        Some(st) => {
          e.state = Some(st)
          let ctx : BuildContext = { elem_id: e.id, theme_ref: theme, tree: Some(self), dep_sink: None }
          st.init_state(ctx)
        }
        None => ()
      }
    WidgetCategory::Inherited => {
      let m : Map[TypeId, ElementNode] = Map::new()
      for (k, v) in e.inherited_map {
        m[k] = v
      }
      m[wimpl.type_id()] = e
      e.inherited_map = m
    }
    WidgetCategory::RenderObject => {
      let ctx : BuildContext = { elem_id: e.id, theme_ref: theme, tree: Some(self), dep_sink: None }
      match wimpl.create_render_object(ctx) {
        Some(ro) => {
          e.custom_render = Some(ro)
          e.render = Some(RenderNode::new(e.id, RenderKind::Custom(ro)))
        }
        None => ()
      }
    }
    WidgetCategory::Component => ()
  }
}

///|
/// Rebuild dispatch for a custom widget.
fn UiTree::rebuild_custom(self : UiTree, e : ElementNode, wimpl : &WidgetImpl) -> Unit {
  let ctx : BuildContext = { elem_id: e.id, theme_ref: e.theme, tree: Some(self), dep_sink: None }
  e.slot_cursor = 0
  match wimpl.category() {
    WidgetCategory::Stateful =>
      match e.state {
        Some(st) => {
          let built = st.build(ctx)
          prune_signals(e)
          self.reconcile_children(e, [built], e.theme)
        }
        None => ()
      }
    WidgetCategory::Inherited => {
      let child = wimpl.build(ctx)
      self.reconcile_children(e, [child], e.theme)
    }
    WidgetCategory::RenderObject => {
      match e.custom_render {
        Some(ro) => wimpl.update_render_object(ctx, ro)
        None => ()
      }
      self.reconcile_children(e, wimpl.render_children(), e.theme)
    }
    WidgetCategory::Component => {
      let built = wimpl.build(ctx)
      prune_signals(e)
      self.reconcile_children(e, [built], e.theme)
    }
  }
}

///|
/// Update-time lifecycle for a custom widget (did_update_widget / inherited
/// notification / render object update happens during rebuild).
fn UiTree::update_custom(
  self : UiTree,
  e : ElementNode,
  old_impl : &WidgetImpl,
  new_impl : &WidgetImpl,
) -> Unit {
  let ctx : BuildContext = { elem_id: e.id, theme_ref: e.theme, tree: Some(self), dep_sink: None }
  match new_impl.category() {
    WidgetCategory::Stateful =>
      match e.state {
        Some(st) => st.did_update_widget(ctx, old_impl)
        None => ()
      }
    WidgetCategory::Inherited =>
      if new_impl.update_should_notify(old_impl) {
        let deps : Array[ElementNode] = []
        for d in e.dependents {
          deps.push(d)
        }
        for d in deps {
          match d.state {
            Some(st) => st.did_change_dependencies(ctx)
            None => ()
          }
          self.mark_dirty(d.id)
        }
      }
    _ => ()
  }
}

///|
/// Unmount-time cleanup for a custom widget.
fn UiTree::unmount_custom(self : UiTree, e : ElementNode) -> Unit {
  match e.widget.kind {
    Custom(wimpl) =>
      match wimpl.category() {
        WidgetCategory::Stateful =>
          match e.state {
            Some(st) => st.dispose()
            None => ()
          }
        WidgetCategory::RenderObject =>
          match e.custom_render {
            Some(ro) => wimpl.did_unmount_render_object(ro)
            None => ()
          }
        WidgetCategory::Inherited => {
          // Detach this ancestor from any dependents' cleanup lists.
          for d in e.dependents {
            let kept : Array[ElementNode] = []
            for a in d.inherited_deps {
              if a.id != e.id {
                kept.push(a)
              }
            }
            d.inherited_deps.clear()
            for a in kept {
              d.inherited_deps.push(a)
            }
          }
          e.dependents.clear()
        }
        WidgetCategory::Component => ()
      }
    _ => ()
  }
  e.state = None
  e.custom_render = None
  dispose_slots(e)
  // Release inherited dependencies registered by this element.
  for a in e.inherited_deps {
    let kept : Array[ElementNode] = []
    for d in a.dependents {
      if d.id != e.id {
        kept.push(d)
      }
    }
    a.dependents.clear()
    for d in kept {
      a.dependents.push(d)
    }
  }
  e.inherited_deps.clear()
}

///|
fn widget_global_id(w : Widget) -> Int? {
  match w.key {
    Some(k) => k.global_id()
    None => None
  }
}

///|
/// O(N) keyed child diff (Flutter RenderObjectElement.updateChildren): head/tail
/// synchronous scans, a keyed hash map for the middle segment, GlobalKey reuse
/// across parents, and deferred disposal of unmatched old children.
fn UiTree::update_children(
  self : UiTree,
  parent : ElementNode,
  new_widgets : Array[Widget],
  child_theme : ThemeData,
) -> Unit {
  let old_children : Array[ElementNode] = []
  for oc in parent.children {
    old_children.push(oc)
  }
  parent.children.clear()
  let old_n = old_children.length()
  let new_n = new_widgets.length()
  let new_children : Array[ElementNode] = []

  let mut old_start = 0
  let mut new_start = 0
  let mut old_end = old_n - 1
  let mut new_end = new_n - 1

  // 1. Head scan.
  while old_start <= old_end && new_start <= new_end {
    let ow = old_children[old_start].widget
    let nw = new_widgets[new_start]
    if can_update(ow, nw) {
      let e = old_children[old_start]
      e.parent = Some(parent)
      self.update_element(e, nw, child_theme, parent.depth + 1)
      new_children.push(e)
      old_start = old_start + 1
      new_start = new_start + 1
    } else {
      break
    }
  }
  // 2. Tail scan (collect into a buffer, reversed later).
  let tail : Array[ElementNode] = []
  while old_start <= old_end && new_start <= new_end {
    let ow = old_children[old_end].widget
    let nw = new_widgets[new_end]
    if can_update(ow, nw) {
      let e = old_children[old_end]
      e.parent = Some(parent)
      self.update_element(e, nw, child_theme, parent.depth + 1)
      tail.push(e)
      old_end = old_end - 1
      new_end = new_end - 1
    } else {
      break
    }
  }

  // 3. Middle old segment: index keyed children, keep unkeyed in a pool.
  let keyed : Map[Key, ElementNode] = Map::new()
  let unkeyed : Array[ElementNode] = []
  let used_middle = Array::make(old_n, false)
  for i = old_start; i <= old_end; i = i + 1 {
    let e = old_children[i]
    match e.widget.key {
      Some(k) => keyed[k] = e
      None => unkeyed.push(e)
    }
  }
  let mut unkeyed_cursor = 0

  // 4. Middle new segment: match by GlobalKey / local Key / positional unkeyed.
  for i = new_start; i <= new_end; i = i + 1 {
    let nw = new_widgets[i]
    let mut matched : ElementNode? = None
    match widget_global_id(nw) {
      Some(gid) =>
        match self.global_keys.lookup(gid) {
          Some(e) => {
            // Reclaim a GlobalKey element, possibly from another parent.
            if e.parent is Some(_) && !physical_equal(e.parent.unwrap(), parent) {
              self.detach_from_parent(e)
            }
            matched = Some(e)
          }
          None => ()
        }
      None =>
        match nw.key {
          Some(k) =>
            match keyed.get(k) {
              Some(e) => {
                if can_update(e.widget, nw) {
                  matched = Some(e)
                  let _ = keyed.remove(k)
                }
              }
              None => ()
            }
          None =>
            // Positional reuse among unkeyed old children of the same type.
            while unkeyed_cursor < unkeyed.length() {
              let e = unkeyed[unkeyed_cursor]
              unkeyed_cursor = unkeyed_cursor + 1
              if can_update(e.widget, nw) {
                matched = Some(e)
                break
              } else {
                self.deactivate(e)
              }
            }
        }
    }
    match matched {
      Some(e) => {
        // Mark used so it is not deactivated below.
        for j = old_start; j <= old_end; j = j + 1 {
          if physical_equal(old_children[j], e) {
            used_middle[j] = true
            break
          }
        }
        e.parent = Some(parent)
        e.lifecycle = ElementLifecycle::Active
        self.update_element(e, nw, child_theme, parent.depth + 1)
        new_children.push(e)
      }
      None => {
        let mounted = self.mount_element(nw, child_theme, parent.depth + 1, Some(parent))
        new_children.push(mounted)
      }
    }
  }

  // Append reversed tail.
  let mut t = tail.length() - 1
  while t >= 0 {
    new_children.push(tail[t])
    t = t - 1
  }
  for e in new_children {
    parent.children.push(e)
  }

  // Deactivate unused middle old children (GlobalKey ones stay reclaimable).
  for j = old_start; j <= old_end; j = j + 1 {
    if !used_middle[j] {
      self.deactivate(old_children[j])
    }
  }
}

///|
fn UiTree::detach_from_parent(self : UiTree, e : ElementNode) -> Unit {
  match e.parent {
    Some(p) => {
      let kept : Array[ElementNode] = []
      for c in p.children {
        if !physical_equal(c, e) {
          kept.push(c)
        }
      }
      p.children.clear()
      for c in kept {
        p.children.push(c)
      }
      sync_nearest_ancestor_render(e, self.pipeline)
    }
    None => ()
  }
  e.parent = None
}

///|
/// Move an unmatched element to the inactive list; GlobalKey elements remain
/// registered for reuse, others are disposed at finalize time.
fn UiTree::deactivate(self : UiTree, e : ElementNode) -> Unit {
  e.lifecycle = ElementLifecycle::Inactive
  e.parent = None
  // Both GlobalKey and local elements stay reclaimable until finalize; GlobalKey
  // ones may be re-claimed by id, others are simply disposed at frame end.
  self.global_keys.deactivate(e)
}

///|
/// Dispose all inactive elements that were not reclaimed this frame.
pub fn UiTree::finalize_tree(self : UiTree) -> Unit {
  let inactive = self.global_keys.take_inactive()
  for e in inactive {
    if e.lifecycle == ElementLifecycle::Inactive {
      e.lifecycle = ElementLifecycle::Defunct
      match widget_global_id(e.widget) {
        Some(gid) => self.global_keys.unregister(gid)
        None => ()
      }
      self.unmount_node(e)
    }
  }
}