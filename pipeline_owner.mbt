// PipelineOwner (M2): depth-ordered dirty queues for incremental layout and paint,
// plus Relayout / Repaint boundary aware dirty propagation on RenderNode.
//
// mark_needs_layout walks up the parent chain only as far as the node's relayout
// boundary; mark_needs_paint stops at the first repaint boundary. flush_layout
// re-lays just the dirty boundary subtrees, leaving unaffected siblings and
// ancestors untouched (their cached sizes and DisplayLists survive).

///|
/// Whether a kind's size is fully determined by its constraints (not its child),
/// making it a natural relayout boundary.
fn kind_sized_by_parent(kind : RenderKind) -> Bool {
  match kind {
    RenderKind::Box(Some(_), Some(_)) => true
    RenderKind::Image(_, _, _) => true
    RenderKind::CustomPaint(_, _) => true
    RenderKind::TextField(_, _, _, _, _) => true
    RenderKind::ListView(_, _, _) => true
    RenderKind::ScrollViewport(_, _) => true
    _ => false
  }
}

///|
pub fn RenderNode::layout_count(self : RenderNode) -> Int {
  self.layout_count
}

///|
pub fn RenderNode::relayout_boundary(self : RenderNode) -> RenderNode? {
  self.relayout_boundary
}

///|
pub fn RenderNode::is_repaint_boundary(self : RenderNode) -> Bool {
  self.is_repaint_boundary
}

///|
pub fn RenderNode::render_depth(self : RenderNode) -> Int {
  self.depth
}

///|
/// Depth-ordered dirty queues owned by a UiTree.
pub struct PipelineOwner {
  priv nodes_needing_layout : Array[RenderNode]
  priv nodes_needing_paint : Array[RenderNode]
}

///|
pub fn PipelineOwner::new() -> PipelineOwner {
  { nodes_needing_layout: [], nodes_needing_paint: [] }
}

///|
fn enqueue_unique(arr : Array[RenderNode], node : RenderNode) -> Unit {
  for n in arr {
    if physical_equal(n, node) {
      return
    }
  }
  arr.push(node)
}

///|
pub fn PipelineOwner::flush_layout(self : PipelineOwner) -> Unit {
  if self.nodes_needing_layout.length() == 0 {
    return
  }
  let batch : Array[RenderNode] = []
  for n in self.nodes_needing_layout {
    batch.push(n)
  }
  self.nodes_needing_layout.clear()
  batch.sort_by(fn(a, b) { a.depth - b.depth })
  for n in batch {
    if n.needs_layout {
      match n.last_constraints {
        Some(c) => {
          let _ = n.layout_with(c, n.parent_uses_size)
        }
        None => ()
      }
    }
  }
}

///|
pub fn PipelineOwner::flush_paint(self : PipelineOwner) -> Unit {
  self.nodes_needing_paint.clear()
}

///|
pub fn PipelineOwner::pending_layout_count(self : PipelineOwner) -> Int {
  self.nodes_needing_layout.length()
}

///|
/// Mark this node and ancestors up to its relayout boundary as needing layout.
pub fn RenderNode::mark_needs_layout(
  self : RenderNode,
  owner : PipelineOwner,
) -> Unit {
  self.needs_layout = true
  let boundary = match self.relayout_boundary {
    Some(b) => b
    None => self
  }
  let mut cur : RenderNode? = Some(self)
  while true {
    match cur {
      Some(node) => {
        node.needs_layout = true
        if physical_equal(node, boundary) {
          enqueue_unique(owner.nodes_needing_layout, node)
          break
        }
        cur = node.parent
      }
      None => {
        enqueue_unique(owner.nodes_needing_layout, self)
        break
      }
    }
  }
}

///|
/// Mark this node and ancestors up to the first repaint boundary as needing
/// paint, invalidating cached DisplayLists only within that boundary.
pub fn RenderNode::mark_needs_paint(
  self : RenderNode,
  owner : PipelineOwner,
) -> Unit {
  let mut cur : RenderNode? = Some(self)
  while true {
    match cur {
      Some(node) => {
        node.needs_paint = true
        node.cached_dl = None
        if node.is_repaint_boundary {
          enqueue_unique(owner.nodes_needing_paint, node)
          break
        }
        cur = node.parent
      }
      None => break
    }
  }
}