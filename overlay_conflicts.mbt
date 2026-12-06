///|
fn preserve_base_handles(
  base : Tree,
  patch : Tree,
  handles : Map[UInt32, String],
) -> Unit raise FdtError {
  let substitutions : Map[UInt32, UInt32] = Map([])
  for _, fragment in patch.root.children {
    if fragment.child("__overlay__") is Some(content) {
      let path = target_path(fragment, handles) catch { _ => continue }
      if base.at(path) is Some(existing) {
        collect_substitutions(existing, content, substitutions)
      }
    }
  }
  if !substitutions.is_empty() &&
    patch.root.child("__local_fixups__") is Some(fixups) {
    local_fixups(patch.root, fixups, fn(id) {
      substitutions.get_or_default(id, id)
    })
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
