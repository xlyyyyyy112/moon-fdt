///|
test "JSON inspection snapshot reconstructs 64-bit reservations and tree" {
  let original = sample_tree()
  assert_eq(encode(tree_from_json(original.json())), encode(original))
  let tree = Tree::new(
    reservations=[{ address: 0xffffffffffffffffUL, size: 1UL, }],
    boot_cpu=0xffffffffU,
  )
  let decoded = tree_from_json(tree.json())
  assert_eq(decoded.reservations(), tree.reservations())
  assert_eq(decoded.boot_cpu(), tree.boot_cpu())
}

///|
test "JSON snapshot rejects overflow and fractional CPU IDs" {
  let out_of_range : Json = {
    "boot_cpu": 0,
    "reservations": [{ "address": "18446744073709551616", "size": "1" }],
    "root": { "properties": {}, "children": {} },
  }
  let fractional : Json = {
    "boot_cpu": 0.1,
    "reservations": [],
    "root": { "properties": {}, "children": {} },
  }
  assert_true(
    (Ok(tree_from_json(out_of_range)) catch { e => Err(e) }) is Err(_),
  )
  assert_true((Ok(tree_from_json(fractional)) catch { e => Err(e) }) is Err(_))
}

///|
test "hardware contract verifies regions, resources and compatible values together" {
  let tree = resource_tree()
  let path = "/bus/sensor@20"
  let contract : Json = {
    "version": 1,
    "checks": [
      { "kind": "exists", "path": "/bus" },
      { "kind": "absent", "path": "/broken" },
      { "kind": "has-property", "path": "/bus", "property": "ranges" },
      {
        "kind": "region",
        "path": path,
        "index": 0,
        "address": "32",
        "size": "4",
      },
      {
        "kind": "link",
        "path": path,
        "property": "clocks",
        "provider": "/clock",
      },
      { "kind": "compatible", "path": path, "value": "moon,sensor" },
      {
        "kind": "bytes",
        "path": path,
        "property": "phandle",
        "hex": "0000000c",
      },
    ],
  }
  let checks = parse_contract(contract)
  assert_eq(inspect_contract(tree, checks), [])
  tree.at(path).unwrap().set("reg", b"x")
  tree.at(path).unwrap().set("clocks", encode_cells([99U]))
  let issues = inspect_contract(tree, checks)
  assert_eq(issues.length(), 2)
  assert_true(issues.all(fn(issue) { issue.path == path }))
}

///|
test "hardware contract rejects unknown version and malformed rule" {
  let unknown : Json = { "version": 2, "checks": [] }
  let invalid : Json = {
    "version": 1,
    "checks": [{ "kind": "exists", "path": "bus" }],
  }
  assert_true((Ok(parse_contract(unknown)) catch { e => Err(e) }) is Err(_))
  assert_true((Ok(parse_contract(invalid)) catch { e => Err(e) }) is Err(_))
}
