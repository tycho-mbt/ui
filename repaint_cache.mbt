// M2 RepaintBoundary offscreen GPU texture promotion policy: a boundary that stays
// unchanged for several consecutive frames while its surroundings repaint is
// rasterized once into an offscreen texture and thereafter blitted as a single
// quad. A byte budget with LRU eviction bounds VRAM usage (default 64 MB).

///|
priv struct CacheEntry {
  node_id : Int
  bytes : Int
  mut last_used : Int
}

///|
pub struct RepaintBoundaryCache {
  priv budget_bytes : Int
  priv mut used_bytes : Int
  priv mut frame : Int
  priv entries : Array[CacheEntry]
}

///|
pub fn RepaintBoundaryCache::new(
  budget_bytes? : Int = 64 * 1024 * 1024,
) -> RepaintBoundaryCache {
  { budget_bytes, used_bytes: 0, frame: 0, entries: [] }
}

///|
/// A boundary is eligible for promotion after this many stable frames.
pub const K_PROMOTION_STABLE_FRAMES : Int = 3

///|
pub fn RepaintBoundaryCache::should_promote(stable_frames : Int) -> Bool {
  stable_frames >= K_PROMOTION_STABLE_FRAMES
}

///|
pub fn RepaintBoundaryCache::used_bytes(self : RepaintBoundaryCache) -> Int {
  self.used_bytes
}

///|
pub fn RepaintBoundaryCache::entry_count(self : RepaintBoundaryCache) -> Int {
  self.entries.length()
}

///|
fn bytes_for_size(width : Float, height : Float) -> Int {
  let w = @tmath.max_f((1.0 : Float), width).to_int()
  let h = @tmath.max_f((1.0 : Float), height).to_int()
  w * h * 4
}

///|
/// Record a promotion (or touch) and evict least-recently-used entries until the
/// budget is satisfied. Returns the node ids whose textures must be released.
pub fn RepaintBoundaryCache::note_use(
  self : RepaintBoundaryCache,
  node_id : Int,
  width : Float,
  height : Float,
) -> Array[Int] {
  self.frame = self.frame + 1
  let bytes = bytes_for_size(width, height)
  let mut found = false
  for e in self.entries {
    if e.node_id == node_id {
      e.last_used = self.frame
      found = true
    }
  }
  if !found {
    self.entries.push({ node_id, bytes, last_used: self.frame })
    self.used_bytes = self.used_bytes + bytes
  }
  let evicted : Array[Int] = []
  while self.used_bytes > self.budget_bytes && self.entries.length() > 0 {
    // Find LRU entry.
    let mut lru = 0
    for i = 1; i < self.entries.length(); i = i + 1 {
      if self.entries[i].last_used < self.entries[lru].last_used {
        lru = i
      }
    }
    let e = self.entries[lru]
    self.used_bytes = self.used_bytes - e.bytes
    evicted.push(e.node_id)
    let _ = self.entries.remove(lru)
  }
  evicted
}

///|
/// Release a specific entry (e.g. when its boundary repaints).
pub fn RepaintBoundaryCache::release(self : RepaintBoundaryCache, node_id : Int) -> Unit {
  let kept : Array[CacheEntry] = []
  for e in self.entries {
    if e.node_id == node_id {
      self.used_bytes = self.used_bytes - e.bytes
    } else {
      kept.push(e)
    }
  }
  self.entries.clear()
  for e in kept {
    self.entries.push(e)
  }
}

///|
/// Collect repaint-boundary render nodes eligible for promotion (stable, cached,
/// not yet promoted).
pub fn collect_promotable_boundaries(
  root : RenderNode,
  out : Array[RenderNode],
) -> Unit {
  if root.is_repaint_boundary &&
    RepaintBoundaryCache::should_promote(root.stable_frames()) &&
    root.cached_dl is Some(_) &&
    root.promoted_image() is None {
    out.push(root)
  }
  for c in root.children {
    collect_promotable_boundaries(c, out)
  }
}