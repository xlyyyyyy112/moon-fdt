///|
/// Apply an overlay atomically, leaving both input trees available for reuse.
pub fn apply_overlay(base : Tree, overlay : Tree) -> Tree raise FdtError {
  let result = clone_tree(base)
  let patch = clone_tree(overlay)
  let handles : Map[UInt32, String] = Map([])
  let delta = index_handles(result.root, "/", handles)
  shift_handles(patch.root, delta, true)
  if patch.root.child("__local_fixups__") is Some(fixups) {
    local_fixups(patch.root, fixups, fn(id : UInt32) -> UInt32 raise FdtError {
      shifted(id, delta)
    })
  }
  if patch.root.child("__fixups__") is Some(fixups) {
    external_fixups(result, patch, fixups)
  }
  preserve_base_handles(result, patch, handles)
  let targets : Map[String, String] = Map([])
  for name, fragment in patch.root.children {
    if fragment.child("__overlay__") is Some(content) {
      let path = target_path(fragment, handles)
      guard result.at(path) is Some(destination) else {
        raise Invalid("missing overlay target: " + path)
      }
      merge_node(destination, content)
      targets.set(name, path)
      let depth = if path == "/" {
        0
      } else {
        path.split("/").collect().length() - 1
      }
      add_fragment_handles(content, path, handles, depth)
    }
  }
  update_symbols(result, patch, targets)
  result
}

///|
fn cell(value : Bytes) -> UInt32 raise FdtError {
  guard value.length() == 4 else { raise Invalid("expected a 32-bit cell") }
  u32(value, 0)
}

///|
fn cell_bytes(value : UInt32) -> Bytes {
  let out : Array[Byte] = []
  push_u32(out, value)
  Bytes::from_array(out)
}

///|
fn read_handle(node : Node) -> UInt32? raise FdtError {
  match (node.property("phandle"), node.property("linux,phandle")) {
    (None, None) => None
    (Some(value), alternate) | (alternate, Some(value)) => {
      let id = cell(value)
      guard id != 0U && id != 0xffffffffU else {
        raise Invalid("reserved phandle")
      }
      if alternate is Some(other) && cell(other) != id {
        raise Invalid("inconsistent phandle properties")
      }
      Some(id)
    }
  }
}

///|
fn index_handles(
  node : Node,
  path : String,
  index : Map[UInt32, String],
) -> UInt32 raise FdtError {
  let mut highest = add_handle(node, path, index)
  for name, child in node.children {
    if path != "/" || !overlay_metadata(name) {
      let id = index_handles(child, child_path(path, name), index)
      if id > highest {
        highest = id
      }
    }
  }
  highest
}

///|
fn add_handle(
  node : Node,
  path : String,
  index : Map[UInt32, String],
) -> UInt32 raise FdtError {
  guard read_handle(node) is Some(id) else { return 0U }
  if index.get(id) is Some(other) && other != path {
    raise Invalid("duplicate phandle")
  }
  index.set(id, path)
  id
}

///|
fn add_fragment_handles(
  node : Node,
  path : String,
  index : Map[UInt32, String],
  depth : Int32,
) -> Unit raise FdtError {
  guard depth < 256 else { raise Invalid("overlay exceeds tree nesting limit") }
  ignore(add_handle(node, path, index))
  for name, child in node.children {
    add_fragment_handles(child, child_path(path, name), index, depth + 1)
  }
}

///|
fn shifted(id : UInt32, delta : UInt32) -> UInt32 raise FdtError {
  guard id != 0U && id < 0xffffffffU - delta else {
    raise Invalid("phandle overflow")
  }
  id + delta
}

///|
fn overlay_metadata(name : String) -> Bool {
  name == "__symbols__" || name == "__fixups__" || name == "__local_fixups__"
}

///|
fn shift_handles(
  node : Node,
  delta : UInt32,
  root : Bool,
) -> Unit raise FdtError {
  if read_handle(node) is Some(id) {
    let value = cell_bytes(shifted(id, delta))
    for name in ["phandle", "linux,phandle"] {
      if node.properties.contains(name) {
        node.properties.set(name, value)
      }
    }
  }
  for name, child in node.children {
    if !root || !overlay_metadata(name) {
      shift_handles(child, delta, false)
    }
  }
}

///|
fn replace_cell(
  node : Node,
  name : String,
  offset : UInt32,
  value : UInt32,
) -> Unit raise FdtError {
  guard node.property(name) is Some(bytes) &&
    bytes.length() >= 4 &&
    offset <= (bytes.length() - 4).reinterpret_as_uint() else {
    raise Invalid("fixup outside property: " + name)
  }
  let at = offset.reinterpret_as_int()
  let out : Array[Byte] = []
  for i in 0..<at {
    out.push(bytes[i])
  }
  push_u32(out, value)
  for i in (at + 4)..<bytes.length() {
    out.push(bytes[i])
  }
  node.properties.set(name, Bytes::from_array(out))
}

///|
fn local_fixups(
  node : Node,
  fixups : Node,
  transform : (UInt32) -> UInt32 raise FdtError,
) -> Unit raise FdtError {
  for name, offsets in fixups.properties {
    guard offsets.length() % 4 == 0 && node.property(name) is Some(original) else {
      raise Invalid("invalid local fixup property: " + name)
    }
    if offsets.is_empty() {
      continue
    }
    let bytes : Array[Byte] = []
    for byte in original {
      bytes.push(byte)
    }
    for i in 0..<(offsets.length() / 4) {
      let offset = u32(offsets, i * 4)
      guard original.length() >= 4 &&
        offset <= (original.length() - 4).reinterpret_as_uint() else {
        raise Invalid("local fixup outside property: " + name)
      }
      let at = offset.reinterpret_as_int()
      let mut id = 0U
      for j in 0..<4 {
        id = (id << 8) | bytes[at + j].to_uint()
      }
      let value = transform(id)
      for j in 0..<4 {
        bytes[at + j] = (value >> (24 - 8 * j)).to_byte()
      }
    }
    node.properties.set(name, Bytes::from_array(bytes))
  }
  for name, nested in fixups.children {
    guard node.child(name) is Some(child) else {
      raise Invalid("local fixup node missing")
    }
    local_fixups(child, nested, transform)
  }
}

///|
fn single_string(bytes : Bytes) -> String raise FdtError {
  let (value, end) = cstring(bytes, 0, bytes.length())
  guard end == bytes.length() else { raise Invalid("expected one string") }
  value
}

///|
fn decimal(value : String) -> UInt32 raise FdtError {
  guard !value.is_empty() else { raise Invalid("missing fixup offset") }
  let mut acc = 0U
  for c in value {
    guard c >= '0' && c <= '9' else { raise Invalid("invalid fixup offset") }
    let digit = (c.to_int() - 48).reinterpret_as_uint()
    guard acc <= (0xffffffffU - digit) / 10U else {
      raise Invalid("fixup offset overflow")
    }
    acc = acc * 10U + digit
  }
  acc
}

///|
fn external_fixups(
  base : Tree,
  overlay : Tree,
  fixups : Node,
) -> Unit raise FdtError {
  guard base.root.child("__symbols__") is Some(symbols) else {
    raise Invalid("base has no symbols")
  }
  for label, locations in fixups.properties {
    guard symbols.property(label) is Some(path) &&
      base.at(single_string(path)) is Some(target) &&
      read_handle(target) is Some(id) else {
      raise Invalid("unresolved symbol: " + label)
    }
    let mut cursor = 0
    while cursor < locations.length() {
      let (location, next) = cstring(locations, cursor, locations.length())
      let parts = location.split(":").collect()
      guard parts.length() == 3 && overlay.at(parts[0].to_owned()) is Some(node) else {
        raise Invalid("invalid external fixup location")
      }
      replace_cell(node, parts[1].to_owned(), decimal(parts[2].to_owned()), id)
      cursor = next
    }
  }
}

///|
fn target_path(
  fragment : Node,
  handles : Map[UInt32, String],
) -> String raise FdtError {
  if fragment.property("target") is Some(value) {
    let id = cell(value)
    if id != 0U {
      guard handles.get(id) is Some(path) else {
        raise Invalid("target phandle does not exist")
      }
      return path
    }
  }
  guard fragment.property("target-path") is Some(value) else {
    raise Invalid("fragment has no target")
  }
  single_string(value)
}

///|
fn child_path(parent : String, name : String) -> String {
  if parent == "/" {
    parent + name
  } else {
    parent + "/" + name
  }
}

///|
fn merge_node(target : Node, overlay : Node) -> Unit {
  for name, value in overlay.properties {
    target.properties.set(name, value)
  }
  for name, child in overlay.children {
    match target.child(name) {
      Some(existing) => merge_node(existing, child)
      None => target.children.set(name, child)
    }
  }
}

///|
fn update_symbols(
  result : Tree,
  patch : Tree,
  targets : Map[String, String],
) -> Unit raise FdtError {
  guard patch.root.child("__symbols__") is Some(additions) else { return }
  let symbols = match result.root.child("__symbols__") {
    Some(node) => node
    None => {
      let node = Node::new("__symbols__")
      result.root.add(node)
      node
    }
  }
  for name, value in additions.properties {
    let source = single_string(value)
    let parts = source.split("/").collect()
    guard parts.length() >= 3 &&
      parts[0].to_owned() == "" &&
      parts[2].to_owned() == "__overlay__" &&
      targets.get(parts[1].to_owned()) is Some(target) else {
      continue
    }
    let mut path = target
    for i in 3..<parts.length() {
      path = child_path(path, parts[i].to_owned())
    }
    symbols.set(name, @utf8.encode(path + "\u0000"))
  }
}
