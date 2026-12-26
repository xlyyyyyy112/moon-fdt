///|
fn sample_tree() -> Tree raise FdtError {
  let tree = Tree::new(
    reservations=[{ address: 0x120000000UL, size: 4096UL, }],
    boot_cpu=3U,
  )
  tree.root.set("compatible", encode_strings(["moon,fdt", "moon,board"]))
  let bus = Node::new("bus")
  let device = Node::new("device@1234")
  device.set("reg", encode_cells([0x1234U, 4U]))
  device.set("enabled", b"")
  device.set("odd-bytes", b"ABC")
  bus.add(device)
  tree.root.add(bus)
  tree
}

///|
test "DTB property encodings and reservation survive roundtrip" {
  let original = sample_tree()
  let decoded = decode(encode(original))
  inspect(decoded.boot_cpu(), content="3")
  inspect(decoded.reservations()[0].address, content="4831838208")
  let node = decoded.at("/bus/device@1234").unwrap()
  inspect(bytes_hex(node.property("reg").unwrap()), content="0000123400000004")
  inspect(node.property("enabled").unwrap().length(), content="0")
  assert_eq(node.property("odd-bytes").unwrap(), b"ABC")
  assert_eq(decoded.json().stringify(), original.json().stringify())
}

///|
test "DTB hostile offsets and section sizes fail before slicing" {
  let encoded = encode(sample_tree())
  for offset in [4, 8, 12, 16, 32, 36] {
    let data = encoded.to_array()
    for i in 0..<4 {
      data[offset + i] = b'\xff'
    }
    let outcome = Ok(decode(Bytes::from_array(data))) catch { e => Err(e) }
    assert_true(outcome is Err(_))
  }
}

///|
test "every truncated prefix is rejected" {
  let encoded = encode(sample_tree())
  for n in 0..<encoded.length() {
    let outcome = Ok(decode(encoded[:n].to_owned())) catch { e => Err(e) }
    assert_true(outcome is Err(_))
  }
}

///|
fn alter_word(bytes : Bytes, offset : Int32, word : UInt32) -> Bytes {
  let out : Array[Byte] = []
  for i in 0..<offset {
    out.push(bytes[i])
  }
  push_u32(out, word)
  for i in (offset + 4)..<bytes.length() {
    out.push(bytes[i])
  }
  Bytes::from_array(out)
}

///|
test "malformed offsets and versions return errors" {
  let original = encode(sample_tree())
  for
    case in [
      (0, 0U),
      (4, 20U),
      (8, 41U),
      (12, 1U),
      (16, 42U),
      (20, 16U),
      (24, 18U),
      (32, 0xffffffffU),
      (36, 0xffffffffU),
    ] {
    let outcome = Ok(decode(alter_word(original, case.0, case.1))) catch {
      e => Err(e)
    }
    assert_true(outcome is Err(_))
  }
}

///|
test "version compatible with v17 can be decoded" {
  let original = encode(sample_tree())
  let future = decode(alter_word(original, 20, 18U))
  assert_eq(future.json().stringify(), sample_tree().json().stringify())
}

///|
test "malformed structure token and missing reservation terminator" {
  let original = encode(sample_tree())
  let at = u32(original, 8).reinterpret_as_int()
  let bad_token = Ok(decode(alter_word(original, at, 0xffffU))) catch {
    e => Err(e)
  }
  assert_true(bad_token is Err(_))
  let unterminated = Ok(decode(alter_word(original, at - 4, 1U))) catch {
    e => Err(e)
  }
  assert_true(unterminated is Err(_))
}

///|
test "typed properties reject malformed lengths and embedded null" {
  let bad_cells = Ok(cells(b"A")) catch { e => Err(e) }
  let bad_strings = Ok(string_list(b"a\x00b")) catch { e => Err(e) }
  let nul_input = Ok(encode_strings(["a\u0000b"])) catch { e => Err(e) }
  assert_true(bad_cells is Err(_))
  assert_true(bad_strings is Err(_))
  assert_true(nul_input is Err(_))
  assert_eq(cells(encode_cells([0U, 0xffffffffU])), [0U, 0xffffffffU])
  assert_eq(string_list(encode_strings(["", "MoonBit", "月兔"])), [
    "", "MoonBit", "月兔",
  ])
}

///|
test "node builder refuses direct and indirect cycles" {
  let first = Node::new("first")
  let second = Node::new("second")
  let direct = Ok(first.add(first)) catch { e => Err(e) }
  assert_true(direct is Err(_))
  first.add(second)
  let indirect = Ok(second.add(first)) catch { e => Err(e) }
  assert_true(indirect is Err(_))
  assert_true(second.child("first") is None)
}
