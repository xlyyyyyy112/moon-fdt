///|
test "DTS text keeps reservation values, flags and unknown bytes" {
  let tree = sample_tree()
  let source = tree.to_dts()
  assert_true(source.has_prefix("/dts-v1/;"))
  assert_true(source.contains("/memreserve/ 4831838208 4096;"))
  assert_true(source.contains("enabled;"))
  assert_true(source.contains("odd-bytes = [41 42 43];"))
}

///|
test "DTS output rejects identifiers that cannot be escaped safely" {
  let tree = Tree::new()
  tree.root.set("forbidden name;", b"")
  assert_true((Ok(tree.to_dts()) catch { e => Err(e) }) is Err(_))
}
