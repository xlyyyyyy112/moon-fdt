///|
#derive(Eq, Debug)
pub(all) struct Interrupt {
  controller : String
  specifier : Array[UInt32]
}

///|
fn interrupt_width(controller : Node) -> Int32 raise FdtError {
  guard controller.property("#interrupt-cells") is Some(raw) else {
    raise Invalid("interrupt provider is missing #interrupt-cells")
  }
  let width = cell(raw)
  guard width > 0U && width <= 32U else {
    raise Invalid("unsupported interrupt cell count")
  }
  width.reinterpret_as_int()
}

///|
fn interrupt_provider(
  tree : Tree,
  paths : Map[UInt32, String],
  handle : UInt32,
) -> (String, Node) raise FdtError {
  guard paths.get(handle) is Some(path) && tree.at(path) is Some(provider) else {
    raise Invalid("unresolved interrupt controller: \{handle}")
  }
  (path, provider)
}

///|
fn read_interrupts_extended(
  tree : Tree,
  value : Bytes,
  paths : Map[UInt32, String],
) -> Array[Interrupt] raise FdtError {
  let values = cells(value)
  let result : Array[Interrupt] = []
  let mut at = 0
  while at < values.length() {
    let (controller, node) = interrupt_provider(tree, paths, values[at])
    at += 1
    let width = interrupt_width(node)
    guard values.length() - at >= width else {
      raise Invalid("truncated interrupts-extended specifier")
    }
    result.push({ controller, specifier: values[at:at + width].to_owned(), })
    at += width
  }
  result
}

///|
fn interrupt_ancestor(
  tree : Tree,
  path : String,
  paths : Map[UInt32, String],
) -> (String, Node) raise FdtError {
  let seen : Map[String, Bool] = Map([])
  let mut current = path
  while true {
    guard !seen.contains(current) && tree.at(current) is Some(node) else {
      raise Invalid("cyclic or missing interrupt parent")
    }
    seen.set(current, true)
    let (next, parent) = match node.property("interrupt-parent") {
      Some(raw) => interrupt_provider(tree, paths, cell(raw))
      None => {
        guard parent_path(current) is Some(next) &&
          tree.at(next) is Some(parent) else {
          raise Invalid("node has no interrupt parent")
        }
        (next, parent)
      }
    }
    if parent.property("#interrupt-cells") is Some(_) {
      return (next, parent)
    }
    current = next
  }
  raise Invalid("unreachable interrupt parent")
}

///|
/// Resolve interrupt tuples to their immediate provider. Interrupt-map translation is separate.
pub fn Tree::interrupts(
  self : Tree,
  path : String,
) -> Array[Interrupt] raise FdtError {
  guard self.at(path) is Some(node) else {
    raise Invalid("device path does not exist")
  }
  if node.property("interrupts-extended") is Some(value) {
    return read_interrupts_extended(self, value, self.phandles())
  }
  guard node.property("interrupts") is Some(raw) else { return [] }
  let (controller, provider) = interrupt_ancestor(self, path, self.phandles())
  let width = interrupt_width(provider)
  let words = cells(raw)
  guard words.length() % width == 0 else {
    raise Invalid("incomplete interrupt specifier")
  }
  let result : Array[Interrupt] = []
  for i in 0..<(words.length() / width) {
    let at = i * width
    result.push({ controller, specifier: words[at:at + width].to_owned(), })
  }
  result
}
