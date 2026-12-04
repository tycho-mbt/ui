// AppRunner (live interactive window loop) and WidgetTester (headless automated testing).

fn route_key_to_text_ctrl(
  tree : UiTree,
  key : @plat.KeyCode,
  mods : @plat.Modifiers,
  sc : @rhi.Swapchain?,
) -> Bool {
  let shift = mods.shift
  let ctrl = mods.ctrl
  if key == @plat.KeyCode::Tab {
    tree.cycle_text_focus(shift)
    return true
  }
  match tree.focused_text_controller() {
    Some(tc) => {
      if ctrl {
        if key == @plat.KeyCode::A {
          tc.select_all()
          return true
        }
        if key == @plat.KeyCode::C {
          let sel = tc.selected_text()
          if sel != "" {
            match sc {
              Some(s) => s.set_clipboard_text(sel)
              None => ()
            }
          }
          return true
        }
        if key == @plat.KeyCode::X {
          let sel = tc.selected_text()
          if sel != "" {
            match sc {
              Some(s) => s.set_clipboard_text(sel)
              None => ()
            }
            let _ = tc.delete_selection()
          }
          return true
        }
        if key == @plat.KeyCode::V {
          match sc {
            Some(s) => tc.insert_text(s.clipboard_text())
            None => ()
          }
          return true
        }
        if key == @plat.KeyCode::Z {
          if shift { tc.redo() } else { tc.undo() }
          return true
        }
        if key == @plat.KeyCode::Y {
          tc.redo()
          return true
        }
      }
      if key == @plat.KeyCode::Backspace {
        tc.backspace()
        return true
      }
      if key == @plat.KeyCode::Delete {
        tc.delete_forward()
        return true
      }
      if key == @plat.KeyCode::Left {
        tc.move_left(select=shift)
        return true
      }
      if key == @plat.KeyCode::Right {
        tc.move_right(select=shift)
        return true
      }
      if key == @plat.KeyCode::Home {
        tc.move_home(select=shift)
        return true
      }
      if key == @plat.KeyCode::End {
        tc.move_end(select=shift)
        return true
      }
      if key == @plat.KeyCode::Return && tc.multiline {
        tc.insert_char('\n')
        return true
      }
      false
    }
    None => tree.focus.dispatch_key(key.to_keysym(), mods.bits())
  }
}

///|
pub struct AppRunner {
  dev : @rhi.Device
  renderer : @t2d.Renderer2D
  tree : UiTree
  arena : GestureArena
  controllers : Array[AnimationController]
  mut inspector_enabled : Bool
  priv mut last_stats : FrameStats
  priv mut last_gpu_ms : Double
  priv clear_color : @t2d.Color
  priv repaint_cache : RepaintBoundaryCache
}

///|
pub fn AppRunner::new(
  dev : @rhi.Device,
  root : Widget,
  theme? : ThemeData = ThemeData::dark(),
  clear_color? : @t2d.Color = ColorScheme::dark().background,
) -> AppRunner raise @rhi.RhiError {
  let renderer = @t2d.Renderer2D::new(dev)
  let tree = UiTree::new(theme~)
  tree.mount_root(root)
  {
    dev,
    renderer,
    tree,
    arena: GestureArena::new(),
    controllers: [],
    inspector_enabled: false,
    last_stats: {
      build_ms: 0.0,
      layout_ms: 0.0,
      paint_ms: 0.0,
      gpu_ms: 0.0,
      element_count: 0,
      render_count: 0,
    },
    last_gpu_ms: 0.0,
    clear_color,
    repaint_cache: RepaintBoundaryCache::new(),
  }
}

///|
pub fn AppRunner::add_animation(self : AppRunner, ctrl : AnimationController) -> Unit {
  self.controllers.push(ctrl)
}

///|
pub fn AppRunner::set_inspector(self : AppRunner, enabled : Bool) -> Unit {
  self.inspector_enabled = enabled
}

///|
pub fn AppRunner::stats(self : AppRunner) -> FrameStats {
  self.last_stats
}

///|
pub fn AppRunner::pump_frame(
  self : AppRunner,
  width : Float,
  height : Float,
  dt_sec? : Double = 0.016,
) -> @t2d.DisplayList {
  for c in self.controllers {
    let _ = c.tick(dt_sec)
  }
  // Phase 1: transient callbacks (tickers + element-managed controllers).
  self.tree.scheduler.tick_transient(dt_sec)
  // Phase 2: microtasks / reactive effect flush.
  self.tree.scheduler.flush_microtasks()
  let t0 = @rhi.Swapchain::time()
  self.tree.flush_builds()
  let t1 = @rhi.Swapchain::time()
  self.tree.layout_root(width, height)
  if self.tree.sync_list_viewports() {
    self.tree.flush_builds()
    self.tree.layout_root(width, height)
  }
  let t2 = @rhi.Swapchain::time()
  let base_dl = self.tree.build_display_list()
  // M2: promote stable repaint boundaries to offscreen GPU textures (best-effort).
  self.promote_repaint_boundaries()
  let dl = if self.inspector_enabled {
    let c = @t2d.Canvas::new()
    c.draw_display_list(base_dl)
    self.tree.debug_paint_inspector(c)
    c.finish()
  } else {
    base_dl
  }
  let t3 = @rhi.Swapchain::time()
  // Phase 6: post-frame callbacks and frame counter.
  self.tree.scheduler.flush_post_frame()
  self.last_stats = {
    build_ms: (t1 - t0) * 1000.0,
    layout_ms: (t2 - t1) * 1000.0,
    paint_ms: (t3 - t2) * 1000.0,
    gpu_ms: self.last_gpu_ms,
    element_count: self.tree.element_count(),
    render_count: self.tree.render_count(),
  }
  dl
}

///|
// Rasterize eligible stable repaint boundaries into offscreen textures so later
// frames blit a single quad instead of re-recording the DisplayList. Best-effort:
// any RHI failure leaves the DisplayList cache path intact.
fn AppRunner::promote_repaint_boundaries(self : AppRunner) -> Unit {
  let root = match self.tree.render_root() {
    Some(r) => r
    None => return
  }
  let candidates : Array[RenderNode] = []
  collect_promotable_boundaries(root, candidates)
  for rn in candidates {
    let dl = match rn.cached_display_list() {
      Some(d) => d
      None => continue
    }
    let w = @tmath.max_f((1.0 : Float), rn.size.width).to_int()
    let h = @tmath.max_f((1.0 : Float), rn.size.height).to_int()
    try {
      let tex = self.dev.create_texture_format(
        w,
        h,
        @rhi.TextureFormat::RGBA8,
        Bytes::make(0, b'\x00'),
      )
      self.renderer.render_offscreen(tex, dl)
      rn.set_promoted_image(Some(@t2d.Image2D::from_texture(tex)))
      let evicted = self.repaint_cache.note_use(rn.render_id(), rn.size.width, rn.size.height)
      for _id in evicted {
        // Evicted entries fall back to the DisplayList path on next repaint.
        ()
      }
    } catch {
      _ => ()
    }
  }
}

///|
pub fn AppRunner::has_active_animations(self : AppRunner) -> Bool {
  for c in self.controllers {
    if c.is_animating() {
      return true
    }
  }
  self.tree.scheduler.has_active_animations()
}

///|
pub fn AppRunner::run_window(
  self : AppRunner,
  title : String,
  width : Int,
  height : Int,
  dirty_driven? : Bool = true,
) -> Unit raise @rhi.RhiError {
  let sc = self.dev.create_swapchain_desc(
    @rhi.SwapchainDesc::new(
      title,
      width,
      height,
      depth=true,
      depth_format=@rhi.TextureFormat::Depth24Stencil8,
      clear_color=@rhi.ClearColor::rgba(
        self.clear_color.r,
        self.clear_color.g,
        self.clear_color.b,
        self.clear_color.a,
      ),
    ),
  )
  let mut prev_t = @rhi.Swapchain::time()
  let mut quit = false
  let mut needs_render = true
  let mut prev_w = sc.width()
  let mut prev_h = sc.height()
  while !quit && !sc.should_close() {
    let now_t = @rhi.Swapchain::time()
    let dt = if now_t > prev_t { now_t - prev_t } else { 0.016 }
    prev_t = now_t
    match self.tree.focused_text_controller() {
      Some(tc) => {
        let prev_vis = tc.blink_phase < 0.55
        tc.blink_phase = (tc.blink_phase + dt) % 1.0
        if (tc.blink_phase < 0.55) != prev_vis {
          needs_render = true
        }
      }
      None => ()
    }
    let dpr = Float::from_double(sc.content_scale())
    let inv_dpr = if dpr > (0.0 : Float) { (1.0 : Float) / dpr } else { (1.0 : Float) }
    let (mx_d, my_d) = sc.mouse_pos()
    let cur_pos = @t2d.Point::new(
      Float::from_double(mx_d) * inv_dpr,
      Float::from_double(my_d) * inv_dpr,
    )
    let hover_hits = self.tree.hit_test(cur_pos)
    self.arena.update_hover(hover_hits)
    sc.set_cursor_shape(self.arena.desired_cursor())

    for ev in sc.poll_events() {
      needs_render = true
      match ev {
        @plat.Event::CloseRequested => quit = true
        @plat.Event::KeyDown(k, mods) => {
          if k == @plat.KeyCode::Escape {
            if !self.tree.focus.dispatch_key(k.to_keysym(), mods.bits()) {
              quit = true
            }
          } else {
            let _ = route_key_to_text_ctrl(self.tree, k, mods, Some(sc))
          }
        }
        @plat.Event::TextInput(txt) =>
          match self.tree.focused_text_controller() {
            Some(tc) => tc.insert_text(txt)
            None => ()
          }
        @plat.Event::KeyUp(_k, _mods) => ()
        @plat.Event::MouseMove(x, y) => {
          let p = @t2d.Point::new(
            Float::from_int(x) * inv_dpr,
            Float::from_int(y) * inv_dpr,
          )
          self.arena.handle_move(0, p)
        }
        @plat.Event::MouseDown(_btn, x, y) => {
          let p = @t2d.Point::new(
            Float::from_int(x) * inv_dpr,
            Float::from_int(y) * inv_dpr,
          )
          let hits = self.tree.hit_test(p)
          self.tree.clear_text_focus_except(None)
          self.arena.handle_down(0, p, hits)
        }
        @plat.Event::MouseUp(_btn, x, y) => {
          let p = @t2d.Point::new(
            Float::from_int(x) * inv_dpr,
            Float::from_int(y) * inv_dpr,
          )
          let hits = self.tree.hit_test(p)
          self.arena.handle_up(0, p, hits.length() > 0)
        }
        @plat.Event::MouseScroll(dx, dy) => {
          let hits = self.tree.hit_test(cur_pos)
          self.arena.handle_scroll(hits, Float::from_int(dx), Float::from_int(dy))
        }
        _ => ()
      }
    }
    sc.sync_size()
    let cur_w = sc.width()
    let cur_h = sc.height()
    if cur_w != prev_w || cur_h != prev_h {
      prev_w = cur_w
      prev_h = cur_h
      needs_render = true
    }
    if !dirty_driven ||
      needs_render ||
      self.has_active_animations() ||
      self.tree.has_pending_dirty() {
      let vw = Float::from_int(cur_w) * inv_dpr
      let vh = Float::from_int(cur_h) * inv_dpr
      let dl = self.pump_frame(vw, vh, dt_sec=dt)
      let scaled_canvas = @t2d.Canvas::new()
      if dpr != (1.0 : Float) && dpr > (0.0 : Float) {
        scaled_canvas.scale(dpr, dpr)
      }
      scaled_canvas.draw_display_list(dl)
      let g0 = @rhi.Swapchain::time()
      self.renderer.render_swapchain(
        sc,
        scaled_canvas.finish(),
        clear_color=self.clear_color,
        dl_size=(cur_w, cur_h),
      )
      let g1 = @rhi.Swapchain::time()
      self.last_gpu_ms = (g1 - g0) * 1000.0
      needs_render = sc.width() != cur_w || sc.height() != cur_h
    } else {
      @rhi.Swapchain::wait_events(4)
    }
  }
  sc.destroy()
}

///|
// Dispatch one platform event into the tree / gesture arena. Returns true when
// the event requests quitting the window.
fn AppRunner::handle_platform_event(
  self : AppRunner,
  ev : @plat.Event,
  sc : @rhi.Swapchain,
  inv_dpr : Float,
) -> Bool {
  match ev {
    @plat.Event::CloseRequested => true
    @plat.Event::KeyDown(k, mods) => {
      if k == @plat.KeyCode::Escape {
        if !self.tree.focus.dispatch_key(k.to_keysym(), mods.bits()) {
          return true
        }
      } else {
        let _ = route_key_to_text_ctrl(self.tree, k, mods, Some(sc))
      }
      false
    }
    @plat.Event::TextInput(txt) => {
      match self.tree.focused_text_controller() {
        Some(tc) => tc.insert_text(txt)
        None => ()
      }
      false
    }
    @plat.Event::MouseMove(x, y) => {
      let p = @t2d.Point::new(Float::from_int(x) * inv_dpr, Float::from_int(y) * inv_dpr)
      self.arena.handle_move(0, p)
      false
    }
    @plat.Event::MouseDown(_btn, x, y) => {
      let p = @t2d.Point::new(Float::from_int(x) * inv_dpr, Float::from_int(y) * inv_dpr)
      let hits = self.tree.hit_test(p)
      self.tree.clear_text_focus_except(None)
      self.arena.handle_down(0, p, hits)
      false
    }
    @plat.Event::MouseUp(_btn, x, y) => {
      let p = @t2d.Point::new(Float::from_int(x) * inv_dpr, Float::from_int(y) * inv_dpr)
      let hits = self.tree.hit_test(p)
      self.arena.handle_up(0, p, hits.length() > 0)
      false
    }
    @plat.Event::MouseScroll(dx, dy) => {
      let (mx, my) = sc.mouse_pos()
      let cur = @t2d.Point::new(Float::from_double(mx) * inv_dpr, Float::from_double(my) * inv_dpr)
      let hits = self.tree.hit_test(cur)
      self.arena.handle_scroll(hits, Float::from_int(dx), Float::from_int(dy))
      false
    }
    _ => false
  }
}

///|
/// Async cross-target run loop (Native + WebGPU/JS). Drives frames through
/// `@app.next_frame`, which yields to the host event loop so the same application
/// code runs unchanged on desktop and in the browser. The synchronous
/// `run_window` remains available as a desktop convenience entry point.
pub async fn AppRunner::run_async(
  self : AppRunner,
  sc : @rhi.Swapchain,
  dirty_driven? : Bool = true,
) -> Unit raise @rhi.RhiError {
  let mut prev_t = @rhi.Swapchain::time()
  let mut needs_render = true
  let mut prev_w = sc.width()
  let mut prev_h = sc.height()
  let mut quit = false
  while !quit {
    let now_t = @rhi.Swapchain::time()
    let dt = if now_t > prev_t { now_t - prev_t } else { 0.016 }
    prev_t = now_t
    match @app.next_frame(sc) {
      None => break
      Some(events) => {
        let dpr = Float::from_double(sc.content_scale())
        let inv_dpr = if dpr > (0.0 : Float) { (1.0 : Float) / dpr } else { (1.0 : Float) }
        match self.tree.focused_text_controller() {
          Some(tc) => {
            let prev_vis = tc.blink_phase < 0.55
            tc.blink_phase = (tc.blink_phase + dt) % 1.0
            if (tc.blink_phase < 0.55) != prev_vis {
              needs_render = true
            }
          }
          None => ()
        }
        let (mx, my) = sc.mouse_pos()
        let cur_pos = @t2d.Point::new(Float::from_double(mx) * inv_dpr, Float::from_double(my) * inv_dpr)
        let hover_hits = self.tree.hit_test(cur_pos)
        self.arena.update_hover(hover_hits)
        sc.set_cursor_shape(self.arena.desired_cursor())
        for ev in events {
          needs_render = true
          if self.handle_platform_event(ev, sc, inv_dpr) {
            quit = true
          }
        }
        let cur_w = sc.width()
        let cur_h = sc.height()
        if cur_w != prev_w || cur_h != prev_h {
          prev_w = cur_w
          prev_h = cur_h
          needs_render = true
        }
        if !dirty_driven ||
          needs_render ||
          self.has_active_animations() ||
          self.tree.has_pending_dirty() ||
          self.tree.scheduler.has_pending_frame() {
          let vw = Float::from_int(cur_w) * inv_dpr
          let vh = Float::from_int(cur_h) * inv_dpr
          let dl = self.pump_frame(vw, vh, dt_sec=dt)
          let scaled_canvas = @t2d.Canvas::new()
          if dpr != (1.0 : Float) && dpr > (0.0 : Float) {
            scaled_canvas.scale(dpr, dpr)
          }
          scaled_canvas.draw_display_list(dl)
          let g0 = @rhi.Swapchain::time()
          self.renderer.render_swapchain(
            sc,
            scaled_canvas.finish(),
            clear_color=self.clear_color,
            dl_size=(cur_w, cur_h),
          )
          let g1 = @rhi.Swapchain::time()
          self.last_gpu_ms = (g1 - g0) * 1000.0
          needs_render = sc.width() != cur_w || sc.height() != cur_h
        }
      }
    }
  }
}

///|
pub fn AppRunner::destroy(self : AppRunner) -> Unit {
  self.renderer.destroy()
}

///|
// Headless WidgetTester for deterministic synthetic event & pixel Golden tests.
pub struct WidgetTester {
  tree : UiTree
  arena : GestureArena
  width : Float
  height : Float
}

///|
pub fn WidgetTester::new(
  root : Widget,
  width? : Float = (800.0 : Float),
  height? : Float = (600.0 : Float),
  theme? : ThemeData = ThemeData::dark(),
) -> WidgetTester {
  let tree = UiTree::new(theme~)
  tree.mount_root(root)
  let tester : WidgetTester = { tree, arena: GestureArena::new(), width, height }
  let _ = tester.pump_frame()
  tester
}

///|
pub fn WidgetTester::pump_frame(
  self : WidgetTester,
  dt_sec? : Double = 0.016,
) -> @t2d.DisplayList {
  self.tree.scheduler.tick_transient(dt_sec)
  self.tree.scheduler.flush_microtasks()
  self.tree.flush_builds()
  self.tree.layout_root(self.width, self.height)
  if self.tree.sync_list_viewports() {
    self.tree.flush_builds()
    self.tree.layout_root(self.width, self.height)
  }
  let dl = self.tree.build_display_list()
  self.tree.scheduler.flush_post_frame()
  dl
}

///|
pub fn WidgetTester::move_mouse(self : WidgetTester, x : Float, y : Float) -> Unit {
  let pos = @t2d.Point::new(x, y)
  let hits = self.tree.hit_test(pos)
  self.arena.update_hover(hits)
  self.arena.handle_move(0, pos)
  let _ = self.pump_frame()
}

///|
pub fn WidgetTester::tap(self : WidgetTester, x : Float, y : Float) -> Unit {
  let pos = @t2d.Point::new(x, y)
  let hits = self.tree.hit_test(pos)
  self.tree.clear_text_focus_except(None)
  self.arena.handle_down(0, pos, hits)
  let hits_up = self.tree.hit_test(pos)
  self.arena.handle_up(0, pos, hits_up.length() > 0)
  let _ = self.pump_frame()
}

///|
pub fn WidgetTester::scroll(
  self : WidgetTester,
  x : Float,
  y : Float,
  dx : Float,
  dy : Float,
) -> Unit {
  let hits = self.tree.hit_test(@t2d.Point::new(x, y))
  self.arena.handle_scroll(hits, dx, dy)
  let _ = self.pump_frame()
}

///|
pub fn WidgetTester::send_key(
  self : WidgetTester,
  key : @plat.KeyCode,
  shift? : Bool = false,
  ctrl? : Bool = false,
) -> Unit {
  let mods = @plat.Modifiers::new(shift=shift, ctrl=ctrl)
  let _ = route_key_to_text_ctrl(self.tree, key, mods, None)
  let _ = self.pump_frame()
}

///|
pub fn WidgetTester::send_text(self : WidgetTester, text : String) -> Unit {
  match self.tree.focused_text_controller() {
    Some(tc) => tc.insert_text(text)
    None => ()
  }
  let _ = self.pump_frame()
}

///|
pub fn WidgetTester::element_count(self : WidgetTester) -> Int {
  self.tree.element_count()
}

///|
pub fn WidgetTester::render_to_texture(
  self : WidgetTester,
  renderer : @t2d.Renderer2D,
  target : @rhi.Texture,
  clear_color? : @t2d.Color = ColorScheme::dark().background,
) -> Unit raise @rhi.RhiError {
  let dl = self.pump_frame()
  renderer.render_offscreen( target,dl, clear_color~)
}
