///|
test "clean tree has no semantic issues" {
  let tree = mapped_tree()
  assert_eq(tree.validate(), [])
}

///|
test "audit reports independent diagnostics in a single pass" {
  let tree = mapped_tree()
  let bus = tree.at("/bus").unwrap()
  bus.set("#size-cells", b"A")
  bus.set("compatible", b"")
  bus.set("status", b"no terminator")
  bus.set("phandle", encode_cells([12U]))
  tree.at("/aliases").unwrap().set("wrong", encode_strings(["/absent"]))
  let issues = tree.validate()
  assert_eq(issues.length(), 5)
  assert_true(
    issues.any(fn(issue) {
      issue.path == "/bus/sensor@20" && issue.property == Some("phandle")
    }),
  )
  assert_true(
    issues.any(fn(issue) {
      issue.path == "/aliases" && issue.property == Some("wrong")
    }),
  )
}

///|
test "audit detects overflowing reservation without losing exact address" {
  let tree = Tree::new(reservations=[
    { address: 0xffffffffffffffffUL, size: 2UL, },
  ])
  let issues = tree.validate()
  assert_eq(issues.length(), 1)
  assert_eq(issues[0].property, None)
  assert_eq(decode(encode(tree)).reservations(), tree.reservations())
}

///|
test "symbol names that match hardware properties retain metadata semantics" {
  let tree = mapped_tree()
  let symbols = Node::new("__symbols__")
  symbols.set("phandle", encode_strings(["/bus/sensor@20"]))
  symbols.set("compatible", encode_strings(["/bus"]))
  tree.root.add(symbols)
  assert_eq(tree.validate(), [])
  assert_eq(tree.phandles().get(12U), Some("/bus/sensor@20"))
  assert_eq(tree.compatible_nodes("/bus"), [])
}
