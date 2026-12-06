///|
fn test_overlay(path : String) -> (Tree, Node) raise FdtError {
  let patch = Tree::new()
  let fragment = Node::new("fragment@0")
  let body = Node::new("__overlay__")
  fragment.set("target-path", encode_strings([path]))
  fragment.add(body)
  patch.root.add(fragment)
  (patch, body)
}

///|
test "overlay updates a copy and leaves inputs available" {
  let base = sample_tree()
  let (patch, body) = test_overlay("/bus/device@1234")
  body.set("status", encode_strings(["okay"]))
  let merged = apply_overlay(base, patch)
  let device = merged.at("/bus/device@1234").unwrap()
  assert_eq(string_list(device.property("status").unwrap()), ["okay"])
  assert_true(base.at("/bus/device@1234").unwrap().property("status") is None)
  assert_eq(body.property("status").unwrap(), encode_strings(["okay"]))
  let changes = diff(base, merged)
  assert_eq(changes.length(), 1)
  assert_eq(changes[0].kind, Added)
  assert_eq(changes[0].property, Some("status"))
}

///|
test "overlay fails when the path has no target" {
  let base = sample_tree()
  let (patch, body) = test_overlay("/missing")
  body.set("status", encode_strings(["okay"]))
  assert_true((Ok(apply_overlay(base, patch)) catch { e => Err(e) }) is Err(_))
  assert_true(base.at("/missing") is None)
}

///|
test "overlay path can address the root" {
  let base = sample_tree()
  let (patch, body) = test_overlay("/")
  let child = Node::new("new-device")
  child.set("value", encode_cells([7U]))
  body.add(child)
  let merged = apply_overlay(base, patch)
  assert_true(merged.at("/new-device") is Some(_))
  let removed = diff(merged, base)
  assert_eq(removed[0].path, "/new-device")
  assert_eq(removed[0].kind, Removed)
}

///|
test "local fixup adjusts shifted unaligned property cell" {
  let base = sample_tree()
  base.root.set("phandle", encode_cells([20U]))
  let (patch, body) = test_overlay("/bus")
  let device = Node::new("new-device")
  device.set("phandle", encode_cells([1U]))
  device.set("reference", b"A\x00\x00\x00\x01")
  body.add(device)
  let fixups = Node::new("__local_fixups__")
  let fragment = Node::new("fragment@0")
  let nested = Node::new("__overlay__")
  let fix_device = Node::new("new-device")
  fix_device.set("reference", encode_cells([1U]))
  nested.add(fix_device)
  fragment.add(nested)
  fixups.add(fragment)
  patch.root.add(fixups)
  let merged = apply_overlay(base, patch)
  let result = merged.at("/bus/new-device").unwrap()
  assert_eq(result.property("phandle").unwrap(), encode_cells([21U]))
  assert_eq(result.property("reference").unwrap(), b"A\x00\x00\x00\x15")
}

///|
test "phandle overflow and inconsistent aliases fail" {
  let base = sample_tree()
  base.root.set("phandle", encode_cells([0xfffffffdU]))
  let (patch, body) = test_overlay("/bus")
  body.set("phandle", encode_cells([2U]))
  assert_true((Ok(apply_overlay(base, patch)) catch { e => Err(e) }) is Err(_))
  base.root.set("linux,phandle", encode_cells([17U]))
  assert_true((Ok(apply_overlay(base, patch)) catch { e => Err(e) }) is Err(_))
}

///|
test "local fixups preserve repeated unaligned references in one property" {
  let base = sample_tree()
  base.root.set("phandle", encode_cells([20U]))
  let (patch, body) = test_overlay("/bus")
  let device = Node::new("__controller")
  device.set("phandle", encode_cells([1U]))
  device.set("references", b"A\x00\x00\x00\x01B\x00\x00\x00\x01")
  body.add(device)
  let fixups = Node::new("__local_fixups__")
  let fragment = Node::new("fragment@0")
  let nested = Node::new("__overlay__")
  let fix_device = Node::new("__controller")
  fix_device.set("references", encode_cells([1U, 6U]))
  nested.add(fix_device)
  fragment.add(nested)
  fixups.add(fragment)
  patch.root.add(fixups)
  let merged = apply_overlay(base, patch)
  let result = merged.at("/bus/__controller").unwrap()
  assert_eq(result.property("phandle"), Some(encode_cells([21U])))
  assert_eq(
    result.property("references"),
    Some(b"A\x00\x00\x00\x15B\x00\x00\x00\x15"),
  )
}

///|
test "combined overlay cannot exceed the DTB nesting limit" {
  let tree = Tree::new()
  let mut node = tree.root
  let mut path = "/"
  for _ in 0..<255 {
    let child = Node::new("n")
    node.add(child)
    node = child
    path = child_path(path, "n")
  }
  let (patch, body) = test_overlay(path)
  body.add(Node::new("child"))
  let merged = Ok(apply_overlay(tree, patch)) catch { e => Err(e) }
  assert_true(merged is Err(_))
  assert_true(node.child("child") is None)
}
