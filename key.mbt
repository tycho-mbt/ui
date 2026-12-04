// Keys for element reconciliation: local value keys (Int/Str) and GlobalKey for
// cross-parent state preservation, plus a per-UiTree GlobalKeyRegistry.
//
// GlobalKey ids come from a monotonic allocator used purely for identity (it
// holds no per-instance lifecycle state, so multiple UiTree instances never
// pollute one another). The registry that maps ids to live elements is owned by
// each UiTree, keeping element state tree-scoped.

///|
#derive(Eq, Hash, Debug)
pub(all) enum Key {
  IntKey(Int)
  StrKey(String)
  GlobalKey(Int)
}

///|
let g_next_global_key_id : Ref[Int] = Ref(1)

///|
/// A key that uniquely identifies a widget across the whole tree, allowing its
/// element (and hosted State / RenderObject) to be moved between parents without
/// being recreated.
pub struct GlobalKey {
  priv id : Int
}

///|
pub fn GlobalKey::new() -> GlobalKey {
  let id = g_next_global_key_id.val
  g_next_global_key_id.val = id + 1
  GlobalKey::{ id }
}

///|
pub fn GlobalKey::id(self : GlobalKey) -> Int {
  self.id
}

///|
pub fn GlobalKey::key(self : GlobalKey) -> Key {
  Key::GlobalKey(self.id)
}

///|
pub fn Key::is_global(self : Key) -> Bool {
  self is GlobalKey(_)
}

///|
pub fn Key::global_id(self : Key) -> Int? {
  match self {
    GlobalKey(id) => Some(id)
    _ => None
  }
}

///|
/// Per-UiTree registry of GlobalKey -> live element, plus the list of elements
/// deactivated this frame that were not re-claimed by a GlobalKey and must be
/// disposed at finalize time.
pub struct GlobalKeyRegistry {
  priv map : Map[Int, ElementNode]
  priv inactive_elements : Array[ElementNode]
}

///|
pub fn GlobalKeyRegistry::new() -> GlobalKeyRegistry {
  { map: {}, inactive_elements: [] }
}

///|
pub fn GlobalKeyRegistry::register(
  self : GlobalKeyRegistry,
  id : Int,
  elem : ElementNode,
) -> Unit {
  self.map[id] = elem
}

///|
pub fn GlobalKeyRegistry::unregister(self : GlobalKeyRegistry, id : Int) -> Unit {
  let _ = self.map.remove(id)
}

///|
pub fn GlobalKeyRegistry::lookup(
  self : GlobalKeyRegistry,
  id : Int,
) -> ElementNode? {
  self.map.get(id)
}

///|
pub fn GlobalKeyRegistry::deactivate(
  self : GlobalKeyRegistry,
  elem : ElementNode,
) -> Unit {
  self.inactive_elements.push(elem)
}

///|
pub fn GlobalKeyRegistry::take_inactive(
  self : GlobalKeyRegistry,
) -> Array[ElementNode] {
  let out : Array[ElementNode] = []
  for e in self.inactive_elements {
    out.push(e)
  }
  self.inactive_elements.clear()
  out
}