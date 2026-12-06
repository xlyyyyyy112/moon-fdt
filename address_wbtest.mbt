///|
fn mapped_tree() -> Tree raise FdtError {
  let tree = Tree::new()
  tree.root.set("#address-cells", encode_cells([2U]))
  let bus = Node::new("bus")
  bus.set("#address-cells", encode_cells([1U]))
  bus.set("#size-cells", encode_cells([1U]))
  bus.set("ranges", encode_cells([0U, 1U, 0x2000U, 0x1000U]))
  let sensor = Node::new("sensor@20")
  sensor.set("reg", encode_cells([0x20U, 4U, 0x100U, 16U]))
  sensor.set("compatible", encode_strings(["moon,sensor", "moon,interface"]))
  sensor.set("phandle", encode_cells([12U]))
  bus.add(sensor)
  tree.root.add(bus)
  let aliases = Node::new("aliases")
  aliases.set("sensor", encode_strings(["/bus/sensor@20"]))
  tree.root.add(aliases)
  tree
}

///|
test "decode multiple regions and translate to 64-bit parent" {
  let tree = mapped_tree()
  let regions = tree.regions("/bus/sensor@20")
  assert_eq(regions, [
    { address: 0x20UL, size: 4UL, },
    { address: 0x100UL, size: 16UL, },
  ])
  assert_eq(tree.translate("/bus", regions[0]), {
    address: 0x100002020UL,
    size: 4UL,
  })
}

///|
test "empty ranges preserve addresses and missing ranges reject" {
  let tree = mapped_tree()
  let nested = Node::new("nested")
  tree.at("/bus").unwrap().add(nested)
  let region : Region = { address: 32UL, size: 4UL, }
  let absent = Ok(tree.translate("/bus/nested", region)) catch { e => Err(e) }
  assert_true(absent is Err(_))
  nested.set("ranges", b"")
  assert_eq(
    tree.translate("/bus/nested", region),
    tree.translate("/bus", region),
  )
}

///|
test "ranges reject spanning a boundary and ambiguous entries" {
  let tree = mapped_tree()
  let crossing = Ok(tree.translate("/bus", { address: 0xfffUL, size: 2UL, })) catch {
    e => Err(e)
  }
  assert_true(crossing is Err(_))
  tree
  .at("/bus")
  .unwrap()
  .set("ranges", encode_cells([0U, 1U, 0U, 100U, 0U, 2U, 0U, 100U]))
  let ambiguous = Ok(tree.translate("/bus", { address: 30UL, size: 1UL, })) catch {
    e => Err(e)
  }
  assert_true(ambiguous is Err(_))
}

///|
test "find compatible, aliases and phandle paths" {
  let tree = mapped_tree()
  let path = "/bus/sensor@20"
  assert_eq(tree.resolve_alias("sensor"), Some(path))
  assert_eq(tree.resolve_alias("missing"), None)
  assert_eq(tree.compatible_nodes("moon,interface"), [
    { path, name: "sensor@20", },
  ])
  assert_eq(tree.phandles().get(12U), Some(path))
  tree.at("/aliases").unwrap().set("broken", encode_strings(["/missing"]))
  assert_true(
    (Ok(tree.resolve_alias("broken")) catch { e => Err(e) }) is Err(_),
  )
}

///|
test "do not flatten a multi-cell PCI address into 64 bits" {
  let tree = mapped_tree()
  tree.at("/bus").unwrap().set("#address-cells", encode_cells([3U]))
  assert_true(
    (Ok(tree.regions("/bus/sensor@20")) catch { e => Err(e) }) is Err(_),
  )
}

///|
test "identity translation validates the full 64-bit region" {
  let tree = mapped_tree()
  let valid : Region = { address: 0xffffffffffffffffUL, size: 1UL, }
  let invalid : Region = { address: 0xffffffffffffffffUL, size: 2UL, }
  assert_eq(tree.translate("/", valid), valid)
  assert_true(
    (Ok(tree.translate("/", invalid)) catch { e => Err(e) }) is Err(_),
  )
}
