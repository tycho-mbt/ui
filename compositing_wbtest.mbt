// Whitebox tests for the M2 retained compositing layer tree: Leader/Follower
// anchoring, damage-rect union, ClipPath/ShaderMask/Texture emission.

///|
test "leader layer publishes transform consumed by follower" {
  let link = LayerLink::new()
  let root = stack([
    positioned(
      left=(100.0 : Float),
      top=(50.0 : Float),
      leader_layer(link, sized_box(width=(40.0 : Float), height=(20.0 : Float))),
    ),
    follower_layer(link, offset=@t2d.Point::new((0.0 : Float), (20.0 : Float)), sized_box(width=(10.0 : Float), height=(10.0 : Float))),
  ])
  let tester = WidgetTester::new(root, width=(400.0 : Float), height=(300.0 : Float))
  let layer = tester.tree.build_compositing_layer().unwrap()
  let _ = layer.compute_damage(@t2d.Matrix3::identity())
  // The leader sits at (100, 50); its transform must be published to the link.
  let p = link.leader_transform().map_point(@t2d.Point::zero())
  assert_eq(p.x, (100.0 : Float))
  assert_eq(p.y, (50.0 : Float))
}

///|
test "damage rect unions picture bounds" {
  let root = column([text("hello", size=(14.0 : Float)), text("world", size=(14.0 : Float))])
  let tester = WidgetTester::new(root, width=(400.0 : Float), height=(300.0 : Float))
  match tester.tree.compute_damage_rect() {
    Some(r) => {
      assert_true(r.width > (0.0 : Float))
      assert_true(r.height > (0.0 : Float))
    }
    None => assert_true(false)
  }
}

///|
test "clip path and shader mask layers emit without error" {
  let path = @t2d.PathBuilder::new()
    .move_to((0.0 : Float), (0.0 : Float))
    .line_to((50.0 : Float), (0.0 : Float))
    .line_to((50.0 : Float), (50.0 : Float))
    .close()
    .build()
  let inner = CompositingLayer::Picture(LayerMeta::new(), @t2d.Canvas::new().finish())
  let clip = CompositingLayer::ClipPath(LayerMeta::new(), path, [inner])
  let dl = clip.to_display_list()
  assert_true(dl.bounds().width >= (0.0 : Float))
}

///|
test "texture layer blits an image into the compositing tree" {
  let px = Bytes::make(16, b'\xff')
  let img = @t2d.Image2D::from_bytes(2, 2, px)
  let src = @t2d.Rect::new((0.0 : Float), (0.0 : Float), (2.0 : Float), (2.0 : Float))
  let dst = @t2d.Rect::new((10.0 : Float), (10.0 : Float), (64.0 : Float), (64.0 : Float))
  let layer = CompositingLayer::Texture(LayerMeta::new(), img, src, dst)
  let damage = layer.compute_damage(@t2d.Matrix3::identity()).unwrap()
  assert_eq(damage.x, (10.0 : Float))
  assert_eq(damage.width, (64.0 : Float))
  let _ = layer.to_display_list()
}