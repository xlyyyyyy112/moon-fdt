///|
pub fn encode(tree : Tree) -> Bytes raise FdtError {
  let structure : Array[Byte] = []
  let strings : Array[Byte] = []
  emit_node(tree.root, structure, strings, Map([]), 0)
  push_u32(structure, 9U)
  let reserve : Array[Byte] = []
  for entry in tree.reservations {
    guard entry.address != 0UL || entry.size != 0UL else {
      raise Invalid("reservation may not use the terminator")
    }
    push_u64(reserve, entry.address)
    push_u64(reserve, entry.size)
  }
  push_u64(reserve, 0UL)
  push_u64(reserve, 0UL)
  let off_structure = 40 + reserve.length()
  let off_strings = off_structure + structure.length()
  let out : Array[Byte] = []
  for
    value in [
      0xd00dfeedU,
      (off_strings + strings.length()).reinterpret_as_uint(),
      off_structure.reinterpret_as_uint(),
      off_strings.reinterpret_as_uint(),
      40U,
      17U,
      16U,
      tree.boot_cpu,
      strings.length().reinterpret_as_uint(),
      structure.length().reinterpret_as_uint(),
    ] {
    push_u32(out, value)
  }
  for block in [reserve, structure, strings] {
    for byte in block {
      out.push(byte)
    }
  }
  Bytes::from_array(out)
}

///|
fn emit_node(
  node : Node,
  data : Array[Byte],
  strings : Array[Byte],
  index : Map[String, UInt32],
  depth : Int32,
) -> Unit raise FdtError {
  guard depth < 256 else { raise Invalid("tree nesting limit") }
  push_u32(data, 1U)
  push_bytes(data, @utf8.encode(node.name))
  data.push(b'\x00')
  pad4(data)
  for name, value in node.properties {
    let offset = match index.get(name) {
      Some(offset) => offset
      None => {
        let offset = strings.length().reinterpret_as_uint()
        index.set(name, offset)
        push_bytes(strings, @utf8.encode(name))
        strings.push(b'\x00')
        offset
      }
    }
    push_u32(data, 3U)
    push_u32(data, value.length().reinterpret_as_uint())
    push_u32(data, offset)
    push_bytes(data, value)
    pad4(data)
  }
  for _, child in node.children {
    emit_node(child, data, strings, index, depth + 1)
  }
  push_u32(data, 2U)
}
