///|
fn resource_tree() -> Tree raise FdtError {
  let tree = mapped_tree()
  let clock = Node::new("clock")
  clock.set("phandle", encode_cells([1U]))
  clock.set("#clock-cells", encode_cells([1U]))
  tree.root.add(clock)
  let reset = Node::new("reset")
  reset.set("phandle", encode_cells([2U]))
  reset.set("#reset-cells", encode_cells([0U]))
  tree.root.add(reset)
  let consumer = tree.at("/bus/sensor@20").unwrap()
  consumer.set("clocks", encode_cells([1U, 5U, 0U, 1U, 7U]))
  consumer.set("resets", encode_cells([2U]))
  tree
}

///|
test "resource links resolve both indexed and zero-argument providers" {
  let tree = resource_tree()
  let path = "/bus/sensor@20"
  let links = tree.resource_links()
  assert_eq(links, [
    { consumer: path, property: "clocks", provider: "/clock", arguments: [5U], },
    { consumer: path, property: "clocks", provider: "/clock", arguments: [7U], },
    { consumer: path, property: "resets", provider: "/reset", arguments: [], },
  ])
  assert_eq(tree.references(path, "resets", "#reset-cells"), [links[2]])
}

///|
test "resource links report missing provider cells and truncated arguments" {
  let tree = resource_tree()
  let path = "/bus/sensor@20"
  let device = tree.at(path).unwrap()
  device.set("clocks", encode_cells([2U]))
  assert_true((Ok(tree.resource_links()) catch { e => Err(e) }) is Err(_))
  device.set("clocks", encode_cells([1U]))
  assert_true((Ok(tree.resource_links()) catch { e => Err(e) }) is Err(_))
}

///|
test "link differences preserve the multiplicity of repeated references" {
  let tree = resource_tree()
  let baseline = tree.resource_links()
  let path = "/bus/sensor@20"
  tree.at(path).unwrap().set("clocks", encode_cells([1U, 5U, 1U, 5U, 1U, 21U]))
  let updated = tree.resource_links()
  let delta = compare_links(baseline, updated)
  assert_eq(delta.removed, [baseline[1]])
  assert_eq(delta.added, [updated[1], updated[2]])
  assert_eq(compare_links(updated, updated), { added: [], removed: [], })
}
