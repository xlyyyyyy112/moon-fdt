///|
#derive(Eq, Debug)
pub(all) struct Region {
  address : UInt64
  size : UInt64
}

///|
#derive(Eq, Debug)
pub(all) struct AddressRange {
  child : UInt64
  parent : UInt64
  size : UInt64
}

///|
fn parent_path(path : String) -> String? {
  let parts = path.split("/").collect()
  if parts.length() < 2 ||
    parts[0].to_owned() != "" ||
    parts[parts.length() - 1].to_owned() == "" {
    return None
  }
  let buffer = StringBuilder()
  for i in 1..<(parts.length() - 1) {
    buffer.write_string("/")
    buffer.write_string(parts[i].to_owned())
  }
  let parent = buffer.to_string()
  Some(if parent == "" { "/" } else { parent })
}

///|
fn cell_count(
  node : Node,
  name : String,
  default : Int32,
) -> Int32 raise FdtError {
  match node.property(name) {
    None => default
    Some(raw) => {
      let count = cell(raw)
      guard count <= 2U else {
        raise Invalid("only values up to 64 bits are supported for " + name)
      }
      count.reinterpret_as_int()
    }
  }
}

///|
fn cell_words(words : Array[UInt32], at : Int32, count : Int32) -> UInt64 {
  let mut value = 0UL
  for i in at..<(at + count) {
    value = (value << 32) | words[i].to_uint64()
  }
  value
}

///|
/// Decode reg into addresses in the immediate parent bus.
pub fn Tree::regions(
  self : Tree,
  path : String,
) -> Array[Region] raise FdtError {
  guard parent_path(path) is Some(up) &&
    self.at(up) is Some(parent) &&
    self.at(path) is Some(node) else {
    raise Invalid("reg requires an existing non-root node")
  }
  guard node.property("reg") is Some(bytes) else { return [] }
  let width = cell_count(parent, "#address-cells", 2)
  let sizes = cell_count(parent, "#size-cells", 1)
  let words = cells(bytes)
  let stride = width + sizes
  guard stride > 0 && words.length() % stride == 0 else {
    raise Invalid("reg does not contain complete address/size tuples")
  }
  let regions : Array[Region] = []
  for i in 0..<(words.length() / stride) {
    let at = i * stride
    regions.push({
      address: cell_words(words, at, width),
      size: cell_words(words, at + width, sizes),
    })
  }
  regions
}

///|
/// Decode a bus's ranges, or return None if it supplies no mapping.
pub fn Tree::ranges(
  self : Tree,
  path : String,
) -> Array[AddressRange]? raise FdtError {
  guard parent_path(path) is Some(up) &&
    self.at(up) is Some(parent) &&
    self.at(path) is Some(node) else {
    raise Invalid("ranges requires an existing non-root bus")
  }
  guard node.property("ranges") is Some(bytes) else { return None }
  if bytes.is_empty() {
    return Some([])
  }
  let child_width = cell_count(node, "#address-cells", 2)
  let parent_width = cell_count(parent, "#address-cells", 2)
  let sizes = cell_count(node, "#size-cells", 1)
  let stride = child_width + parent_width + sizes
  let words = cells(bytes)
  guard stride > 0 && words.length() % stride == 0 else {
    raise Invalid("ranges does not contain complete tuples")
  }
  let mapping : Array[AddressRange] = []
  for i in 0..<(words.length() / stride) {
    let at = i * stride
    let child = cell_words(words, at, child_width)
    let parent = cell_words(words, at + child_width, parent_width)
    let size = cell_words(words, at + child_width + parent_width, sizes)
    mapping.push({ child, parent, size, })
  }
  Some(mapping)
}

///|
/// Translate one region through every ancestor bus. Empty ranges mean identity.
pub fn Tree::translate(
  self : Tree,
  bus : String,
  region : Region,
) -> Region raise FdtError {
  ignore(span(region))
  let mut path = bus
  let mut address = region.address
  while path != "/" {
    guard parent_path(path) is Some(parent) &&
      self.ranges(path) is Some(mapping) else {
      raise Invalid("address has no mapping through " + path)
    }
    if !mapping.is_empty() {
      address = map_region(mapping, address, region.size)
    }
    path = parent
  }
  { address, size: region.size, }
}

///|
fn map_region(
  ranges : Array[AddressRange],
  address : UInt64,
  size : UInt64,
) -> UInt64 raise FdtError {
  let mut result : UInt64? = None
  for range in ranges {
    if address >= range.child {
      let offset = address - range.child
      if offset < range.size && size <= range.size - offset {
        guard result is None && offset <= 0xffffffffffffffffUL - range.parent else {
          raise Invalid("ambiguous or overflowing address translation")
        }
        let mapped = range.parent + offset
        guard size == 0UL || size - 1UL <= 0xffffffffffffffffUL - mapped else {
          raise Invalid("translated region overflows 64 bits")
        }
        result = Some(mapped)
      }
    }
  }
  guard result is Some(value) else {
    raise Invalid("region does not fit any range")
  }
  value
}
