// SchedulerBinding (M1): a UiTree-scoped frame pipeline owning tickers,
// animation controllers, microtasks and post-frame callbacks. Replaces the
// process-global `g_implicit_controllers` so animation state never leaks across
// instances and is disposed deterministically with the element that created it.
//
// Frame phases (see AppRunner::pump_frame / run_async):
//   0 input/events -> 1 transient callbacks (tickers/animations) ->
//   2 microtasks -> 3 build -> 4 layout -> 5 paint -> 6 finalize/post-frame.

///|
#derive(Eq, Hash)
pub struct TickerId {
  id : Int
}

///|
pub struct SchedulerBinding {
  priv tickers : Map[Int, (Double) -> Bool]
  priv controllers : Array[AnimationController]
  priv scroll_controllers : Array[ScrollController]
  priv post_frame_cbs : Array[() -> Unit]
  priv microtasks : Array[() -> Unit]
  priv mut frame_count : Int64
  priv mut needs_frame : Bool
  priv mut next_ticker_id : Int
}

///|
pub fn SchedulerBinding::new() -> SchedulerBinding {
  {
    tickers: {},
    controllers: [],
    scroll_controllers: [],
    post_frame_cbs: [],
    microtasks: [],
    frame_count: 0L,
    needs_frame: false,
    next_ticker_id: 1,
  }
}

///|
/// Register a per-frame ticker. Returning `false` from the callback stops and
/// unregisters it automatically.
pub fn SchedulerBinding::register_ticker(
  self : SchedulerBinding,
  cb : (Double) -> Bool,
) -> TickerId {
  let id = self.next_ticker_id
  self.next_ticker_id = id + 1
  self.tickers[id] = cb
  self.needs_frame = true
  TickerId::{ id }
}

///|
pub fn SchedulerBinding::unregister_ticker(
  self : SchedulerBinding,
  id : TickerId,
) -> Unit {
  let _ = self.tickers.remove(id.id)
}

///|
pub fn SchedulerBinding::add_post_frame_callback(
  self : SchedulerBinding,
  cb : () -> Unit,
) -> Unit {
  self.post_frame_cbs.push(cb)
}

///|
pub fn SchedulerBinding::schedule_microtask(
  self : SchedulerBinding,
  cb : () -> Unit,
) -> Unit {
  self.microtasks.push(cb)
}

///|
/// Attach an element-managed animation controller (see use_animation_controller).
pub fn SchedulerBinding::attach_controller(
  self : SchedulerBinding,
  ctrl : AnimationController,
) -> Unit {
  for c in self.controllers {
    if physical_equal(c, ctrl) {
      return
    }
  }
  self.controllers.push(ctrl)
}

///|
pub fn SchedulerBinding::detach_controller(
  self : SchedulerBinding,
  ctrl : AnimationController,
) -> Unit {
  let kept : Array[AnimationController] = []
  for c in self.controllers {
    if !physical_equal(c, ctrl) {
      kept.push(c)
    }
  }
  self.controllers.clear()
  for c in kept {
    self.controllers.push(c)
  }
}

///|
/// Attach a scroll controller so its programmatic animation / ballistic fling is
/// advanced each frame (M2).
pub fn SchedulerBinding::attach_scroll_controller(
  self : SchedulerBinding,
  ctrl : ScrollController,
) -> Unit {
  for c in self.scroll_controllers {
    if physical_equal(c, ctrl) {
      return
    }
  }
  self.scroll_controllers.push(ctrl)
}

///|
pub fn SchedulerBinding::active_ticker_count(self : SchedulerBinding) -> Int {
  self.tickers.length()
}

///|
pub fn SchedulerBinding::active_controller_count(
  self : SchedulerBinding,
) -> Int {
  self.controllers.length()
}

///|
pub fn SchedulerBinding::frame_count(self : SchedulerBinding) -> Int64 {
  self.frame_count
}

///|
pub fn SchedulerBinding::schedule_frame(self : SchedulerBinding) -> Unit {
  self.needs_frame = true
}

///|
pub fn SchedulerBinding::has_pending_frame(self : SchedulerBinding) -> Bool {
  self.needs_frame || self.has_active_animations() || self.microtasks.length() > 0
}

///|
pub fn SchedulerBinding::has_active_animations(self : SchedulerBinding) -> Bool {
  for c in self.controllers {
    if c.is_animating() {
      return true
    }
  }
  for sc in self.scroll_controllers {
    if sc.is_active() {
      return true
    }
  }
  self.tickers.length() > 0
}

///|
/// Phase 1: advance tickers and animation controllers by `dt_sec`.
pub fn SchedulerBinding::tick_transient(
  self : SchedulerBinding,
  dt_sec : Double,
) -> Unit {
  let stopped : Array[Int] = []
  for (id, cb) in self.tickers {
    if !cb(dt_sec) {
      stopped.push(id)
    }
  }
  for id in stopped {
    let _ = self.tickers.remove(id)
  }
  for c in self.controllers {
    let _ = c.tick(dt_sec)
  }
  for sc in self.scroll_controllers {
    let _ = sc.tick(dt_sec)
  }
}

///|
/// Phase 2: drain the microtask queue (snapshot to allow re-entrancy).
pub fn SchedulerBinding::flush_microtasks(self : SchedulerBinding) -> Unit {
  while self.microtasks.length() > 0 {
    let batch : Array[() -> Unit] = []
    for m in self.microtasks {
      batch.push(m)
    }
    self.microtasks.clear()
    for m in batch {
      m()
    }
  }
}

///|
/// Phase 6: run post-frame callbacks and advance the frame counter.
pub fn SchedulerBinding::flush_post_frame(self : SchedulerBinding) -> Unit {
  let batch : Array[() -> Unit] = []
  for cb in self.post_frame_cbs {
    batch.push(cb)
  }
  self.post_frame_cbs.clear()
  for cb in batch {
    cb()
  }
  self.frame_count = self.frame_count + 1L
  self.needs_frame = false
}