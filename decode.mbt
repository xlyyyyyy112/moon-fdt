///|
pub fn decode(data : Bytes) -> Tree raise FdtError {
  guard data.length() >= 40 && u32(data, 0) == 0xd00dfeedU else {
    raise Invalid("invalid DTB header")
  }
  let total = span_end(0, u32(data, 4), data.length())
  let structure = span_end(0, u32(data, 8), total)
  let strings = span_end(0, u32(data, 12), total)
  let reserve = span_end(0, u32(data, 16), total)
  let version = u32(data, 20)
  let compatible = u32(data, 24)
  guard version >= 17U && compatible <= 17U && compatible <= version else {
    raise Invalid("unsupported DTB version")
  }
  let strings_end = span_end(strings, u32(data, 32), total)
  let structure_end = span_end(structure, u32(data, 36), total)
  guard reserve >= 40 &&
    reserve % 8 == 0 &&
    structure % 4 == 0 &&
    reserve <= structure &&
    structure_end <= strings else {
    raise Invalid("invalid DTB block layout")
  }
  let reservations = read_reservations(data, reserve, structure)
  let root = read_structure(
    data, structure, structure_end, strings, strings_end,
  )
  { root, reservations, boot_cpu: u32(data, 28), }
}

///|
fn read_reservations(
  data : Bytes,
  start : Int32,
  limit : Int32,
) -> Array[Reservation] raise FdtError {
  let entries : Array[Reservation] = []
  let mut at = start
  while limit - at >= 16 {
    let address = u64(data, at)
    let size = u64(data, at + 8)
    if address == 0UL && size == 0UL {
      return entries
    }
    entries.push({ address, size, })
    at += 16
  }
  raise Invalid("missing reservation terminator")
}

///|
fn read_structure(
  data : Bytes,
  start : Int32,
  limit : Int32,
  strings : Int32,
  strings_end : Int32,
) -> Node raise FdtError {
  let mut at = start
  let stack : Array[Node] = []
  let mut root : Node? = None
  while limit - at >= 4 {
    let token = u32(data, at)
    at += 4
    match token {
      1U => {
        let (name, next) = cstring(data, at, limit)
        at = span_end(next, ((4 - next % 4) % 4).reinterpret_as_uint(), limit)
        guard stack.length() < 256 else { raise Invalid("tree nesting limit") }
        let node = Node::new(name)
        match stack.last() {
          Some(parent) => parent.add(node)
          None => {
            guard root is None && name == "" else {
              raise Invalid("invalid root node")
            }
            root = Some(node)
          }
        }
        stack.push(node)
      }
      2U => {
        guard stack.pop() is Some(_) else {
          raise Invalid("unmatched end node")
        }
      }
      3U => {
        guard stack.last() is Some(node) &&
          node.children.is_empty() &&
          limit - at >= 8 else {
          raise Invalid("property outside node or after child")
        }
        let size = u32(data, at)
        let name_at = span_end(strings, u32(data, at + 4), strings_end)
        let (name, _) = cstring(data, name_at, strings_end)
        at += 8
        let end = span_end(at, size, limit)
        guard !node.properties.contains(name) else {
          raise Invalid("duplicate property")
        }
        node.set(name, data[at:end].to_owned())
        at = span_end(end, ((4 - end % 4) % 4).reinterpret_as_uint(), limit)
      }
      4U => ()
      9U => {
        guard stack.is_empty() && at == limit && root is Some(node) else {
          raise Invalid("invalid structure terminator")
        }
        return node
      }
      _ => raise Invalid("unknown structure token")
    }
  }
  raise Invalid("missing structure terminator")
}
