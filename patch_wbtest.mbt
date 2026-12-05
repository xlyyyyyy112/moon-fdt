///|
test "diff replay reproduces nested additions and property updates" {
  let before = mapped_tree()
  let after = decode(encode(before))
  let branch = Node::new("nested")
  let leaf = Node::new("leaf")
  leaf.set("flag", b"")
  branch.add(leaf)
  after.at("/bus").unwrap().add(branch)
  after.at("/bus/sensor@20").unwrap().set("reg", encode_cells([0x20U, 8U]))
  let replayed = apply_changes(before, diff(before, after))
  assert_eq(replayed.json().stringify(), after.json().stringify())
  let reverted = apply_changes(replayed, diff(after, before))
  assert_eq(reverted.json().stringify(), before.json().stringify())
}

///|
test "diff replay rejects stale properties without mutating the input" {
  let before = mapped_tree()
  let after = decode(encode(before))
  after.root.set("one-more", b"A")
  after.at("/bus/sensor@20").unwrap().set("reg", encode_cells([0x20U, 8U]))
  let changes = diff(before, after)
  before.at("/bus/sensor@20").unwrap().set("reg", encode_cells([0x20U, 12U]))
  let result = Ok(apply_changes(before, changes)) catch { e => Err(e) }
  assert_true(result is Err(_))
  assert_true(before.root.property("one-more") is None)
}

///|
test "diff replay refuses to delete a nonempty node" {
  let before = mapped_tree()
  let request : Change = {
    kind: Removed,
    path: "/bus/sensor@20",
    property: None,
    before: None,
    after: None,
  }
  assert_true(
    (Ok(apply_changes(before, [request])) catch { e => Err(e) }) is Err(_),
  )
}
