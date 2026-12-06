///|
fn memory_tree() -> Tree raise FdtError {
  let tree = Tree::new(reservations=[{ address: 68UL, size: 12UL, }])
  tree.root.set("#address-cells", encode_cells([1U]))
  tree.root.set("#size-cells", encode_cells([1U]))
  let ram = Node::new("memory@0")
  ram.set("device_type", encode_strings(["memory"]))
  ram.set("reg", encode_cells([0U, 64U, 64U, 64U]))
  tree.root.add(ram)
  let reserved = Node::new("reserved-memory")
  reserved.set("#address-cells", encode_cells([1U]))
  reserved.set("#size-cells", encode_cells([1U]))
  reserved.set("ranges", b"")
  let shared = Node::new("shared@20")
  shared.set("reg", encode_cells([32U, 40U]))
  reserved.add(shared)
  let ignored = Node::new("disabled@60")
  ignored.set("reg", encode_cells([96U, 8U]))
  ignored.set("status", encode_strings(["disabled"]))
  reserved.add(ignored)
  tree.root.add(reserved)
  tree
}

///|
test "dynamic reservations cannot be reported as available memory" {
  let tree = memory_tree()
  let reserved = tree.at("/reserved-memory").unwrap()
  let dynamic = Node::new("dma-pool")
  dynamic.set("size", encode_cells([8U]))
  reserved.add(dynamic)
  let result = Ok(tree.memory_layout()) catch { e => Err(e) }
  assert_true(
    result
    is Err(
      Invalid(
        "dynamic reserved-memory address is unknown: /reserved-memory/dma-pool",
      ),
    ),
  )
  dynamic.set("status", encode_strings(["disabled"]))
  assert_eq(tree.memory_layout().reservations.length(), 2)
  dynamic.set("status", encode_strings(["okay"]))
  dynamic.set("reg", encode_cells([8U, 8U]))
  assert_eq(tree.memory_layout().reservations.length(), 3)
}

///|
test "physical memory coalesces then subtracts overlapping reserved intervals" {
  let tree = memory_tree()
  let layout = tree.memory_layout()
  assert_eq(layout.ram.length(), 2)
  assert_eq(layout.reservations.length(), 2)
  assert_eq(layout.available, [
    { address: 0UL, size: 32UL, },
    { address: 80UL, size: 48UL, },
  ])
}

///|
test "reservation across multiple distinct banks is consumed only once" {
  let tree = memory_tree()
  tree.at("/memory@0").unwrap().set("reg", encode_cells([16U, 32U, 70U, 12U]))
  let layout = tree.memory_layout()
  assert_eq(layout.available, [
    { address: 16UL, size: 16UL, },
    { address: 80UL, size: 2UL, },
  ])
}

///|
test "maximal addresses remain representable while overflowing input is rejected" {
  let tree = Tree::new()
  tree.root.set("#address-cells", encode_cells([2U]))
  tree.root.set("#size-cells", encode_cells([2U]))
  let memory = Node::new("memory@ffffffffffffffff")
  memory.set("device_type", encode_strings(["memory"]))
  memory.set("reg", encode_cells([0xffffffffU, 0xffffffffU, 0U, 1U]))
  tree.root.add(memory)
  assert_eq(tree.memory_layout().available, [
    { address: 0xffffffffffffffffUL, size: 1UL, },
  ])
  memory.set("reg", encode_cells([0xffffffffU, 0xffffffffU, 0U, 2U]))
  assert_true((Ok(tree.memory_layout()) catch { e => Err(e) }) is Err(_))
}

///|
test "full address space is reported by two representable regions" {
  let regions : Array[MemoryRegion] = [
    { path: "/a", region: { address: 0UL, size: 0x8000000000000000UL, }, },
    {
      path: "/b",
      region: { address: 0x8000000000000000UL, size: 0x8000000000000000UL, },
    },
  ]
  assert_eq(
    subtract(normalized(regions), []),
    regions.map(fn(item) { item.region }),
  )
}
