///|
test "overlay preserves base phandles when an existing node gets a new label" {
  let base = sample_tree()
  let existing = base.at("/bus/device@1234").unwrap()
  existing.set("phandle", encode_cells([10U]))
  base.root.set("link", encode_cells([10U]))
  let (patch, body) = test_overlay("/bus")
  let target = Node::new("device@1234")
  target.set("phandle", encode_cells([1U]))
  let sibling = Node::new("another")
  sibling.set("link", encode_cells([1U]))
  body.add(target)
  body.add(sibling)
  let fixups = Node::new("__local_fixups__")
  let fragment = Node::new("fragment@0")
  let content = Node::new("__overlay__")
  let local_ref = Node::new("another")
  local_ref.set("link", encode_cells([0U]))
  content.add(local_ref)
  fragment.add(content)
  fixups.add(fragment)
  patch.root.add(fixups)
  let merged = apply_overlay(base, patch)
  assert_eq(merged.phandles().get(10U), Some("/bus/device@1234"))
  assert_eq(merged.root.property("link"), Some(encode_cells([10U])))
  assert_eq(
    merged.at("/bus/another").unwrap().property("link"),
    Some(encode_cells([10U])),
  )
}
