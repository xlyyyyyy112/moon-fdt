///|
fn preserve_base_handles(
  base : Tree,
  patch : Tree,
  handles : Map[UInt32, Node],
) -> Unit raise FdtError {
  let substitutions : Map[UInt32, UInt32] = Map([])
  for _, fragment in patch.root.children {
    if fragment.child("__overlay__") is Some(content) {
      let path = target_path(base, fragment, handles) catch { _ => continue }
      if base.at(path) is Some(existing) {
        collect_substitutions(existing, content, substitutions)
      }
    }
  }
  if !substitutions.is_empty() &&
    patch.root.child("__local_fixups__") is Some(fixups) {
    replace_local_references(patch.root, fixups, substitutions)
  }
}

///|
fn collect_substitutions(
  base : Node,
  patch : Node,
  substitutions : Map[UInt32, UInt32],
) -> Unit raise FdtError {
  if read_handle(base) is Some(original) &&
    read_handle(patch) is Some(incoming) &&
    original != incoming {
    if substitutions.get(incoming) is Some(other) && other != original {
      raise Invalid("overlay phandle assigned to conflicting nodes")
    }
    substitutions.set(incoming, original)
    for name in ["phandle", "linux,phandle"] {
      if patch.properties.contains(name) {
        patch.properties.set(name, cell_bytes(original))
      }
    }
  }
  for name, child in patch.children {
    if base.child(name) is Some(existing) {
      collect_substitutions(existing, child, substitutions)
    }
  }
}

///|
fn replace_local_references(
  node : Node,
  fixups : Node,
  substitutions : Map[UInt32, UInt32],
) -> Unit raise FdtError {
  for name, offsets in fixups.properties {
    guard offsets.length() % 4 == 0 else {
      raise Invalid("invalid local fixup offsets")
    }
    for i in 0..<(offsets.length() / 4) {
      let offset = u32(offsets, i * 4)
      guard node.property(name) is Some(value) &&
        value.length() >= 4 &&
        offset <= (value.length() - 4).reinterpret_as_uint() else {
        raise Invalid("local reference outside property")
      }
      let id = u32(value, offset.reinterpret_as_int())
      if substitutions.get(id) is Some(target) {
        replace_cell(node, name, offset, None, target)
      }
    }
  }
  for name, nested in fixups.children {
    guard node.child(name) is Some(child) else {
      raise Invalid("local fixup node missing")
    }
    replace_local_references(child, nested, substitutions)
  }
}
