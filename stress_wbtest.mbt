///|
fn next_test_word(state : Ref[UInt32]) -> UInt32 {
  let word = state.val * 1664525U + 1013904223U
  state.val = word
  word
}

///|
fn generate_test_tree(seed : UInt32) -> Tree raise FdtError {
  let state = Ref(seed)
  let tree = Tree::new(boot_cpu=seed)
  for i in 0..<(next_test_word(state) % 9U).reinterpret_as_int() {
    let name = "bus@\{i}"
    let bus = Node::new(name)
    bus.set("compatible", encode_strings(["moon,bus"]))
    bus.set("#address-cells", encode_cells([2U]))
    bus.set("#size-cells", encode_cells([1U]))
    bus.set("ranges", b"")
    tree.root.add(bus)
    for j in 0..<(next_test_word(state) % 23U).reinterpret_as_int() {
      let node = Node::new("device@\{j}")
      let length = (next_test_word(state) % 37U).reinterpret_as_int()
      let bytes : Array[Byte] = []
      for _ in 0..<length {
        bytes.push((next_test_word(state) >> 20).to_byte())
      }
      node.set("opaque", Bytes::from_array(bytes))
      node.set("reg", encode_cells([0U, j.reinterpret_as_uint(), 1U]))
      bus.add(node)
    }
  }
  tree
}

///|
test "seeded trees retain structure and exact property bytes" {
  for seed in 1..<65 {
    let base = generate_test_tree(seed.reinterpret_as_uint())
    let bytes = encode(base)
    let reread = decode(bytes)
    assert_eq(diff(base, reread), [])
    assert_eq(encode(reread), bytes)
    assert_eq(reread.boot_cpu(), base.boot_cpu())
  }
}

///|
test "seeded differences survive JSON serialization and replay" {
  for seed in 1..<35 {
    let before = generate_test_tree(seed.reinterpret_as_uint())
    let after = generate_test_tree((seed + 50).reinterpret_as_uint())
    let changes = diff(before, after)
    let serialized = Json::array(changes.map(fn(change) { change.json() }))
    let parsed = parse_changes(serialized)
    assert_eq(parsed, changes)
    assert_eq(diff(apply_changes(before, parsed), after), [])
  }
}

///|
test "hex property parser rejects malformed or incomplete input" {
  for value in ["1", "11Y0", "00月", "0x00"] {
    assert_true((Ok(parse_hex(value)) catch { e => Err(e) }) is Err(_))
  }
  assert_eq(parse_hex("Ff804200"), b"\xff\x80B\x00")
}
