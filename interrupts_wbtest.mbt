///|
fn interrupt_tree() -> Tree raise FdtError {
  let tree = mapped_tree()
  let first = Node::new("intc@1")
  first.set("phandle", encode_cells([1U]))
  first.set("#interrupt-cells", encode_cells([2U]))
  first.set("interrupt-controller", b"")
  tree.root.add(first)
  let second = Node::new("intc@2")
  second.set("phandle", encode_cells([2U]))
  second.set("#interrupt-cells", encode_cells([1U]))
  second.set("interrupt-controller", b"")
  tree.root.add(second)
  tree.at("/bus").unwrap().set("interrupt-parent", encode_cells([1U]))
  tree
}

///|
test "inherited interrupt parent resolves both interrupt tuples" {
  let tree = interrupt_tree()
  let path = "/bus/sensor@20"
  tree.at(path).unwrap().set("interrupts", encode_cells([7U, 1U, 8U, 2U]))
  assert_eq(tree.interrupts(path), [
    { controller: "/intc@1", specifier: [7U, 1U], },
    { controller: "/intc@1", specifier: [8U, 2U], },
  ])
}

///|
test "extended interrupts may name multiple controllers with different widths" {
  let tree = interrupt_tree()
  let path = "/bus/sensor@20"
  let device = tree.at(path).unwrap()
  device.set("interrupts", encode_cells([6U, 4U]))
  device.set("interrupts-extended", encode_cells([1U, 7U, 1U, 2U, 9U]))
  assert_eq(tree.interrupts(path), [
    { controller: "/intc@1", specifier: [7U, 1U], },
    { controller: "/intc@2", specifier: [9U], },
  ])
  device.set("interrupts-extended", encode_cells([1U, 7U]))
  assert_true((Ok(tree.interrupts(path)) catch { e => Err(e) }) is Err(_))
}

///|
test "missing controller and cyclic parent return typed errors" {
  let tree = interrupt_tree()
  let path = "/bus/sensor@20"
  let device = tree.at(path).unwrap()
  device.set("interrupts", encode_cells([5U, 8U]))
  device.set("interrupt-parent", encode_cells([0xffffffffU]))
  assert_true((Ok(tree.interrupts(path)) catch { e => Err(e) }) is Err(_))
  device.set("interrupt-parent", encode_cells([12U]))
  assert_true((Ok(tree.interrupts(path)) catch { e => Err(e) }) is Err(_))
}
