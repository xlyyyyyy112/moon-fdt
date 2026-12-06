///|
#derive(Eq, Debug)
pub(all) struct MemoryRegion {
  path : String
  region : Region
}

///|
#derive(Eq, Debug)
pub(all) struct MemoryLayout {
  ram : Array[MemoryRegion]
  reservations : Array[MemoryRegion]
  available : Array[Region]
}

///|
priv struct Span {
  first : UInt64
  last : UInt64
}

///|
fn span(region : Region) -> Span? raise FdtError {
  if region.size == 0UL {
    return None
  }
  let increment = region.size - 1UL
  guard increment <= 0xffffffffffffffffUL - region.address else {
    raise Invalid("memory region overflows address space")
  }
  Some({ first: region.address, last: region.address + increment, })
}

///|
fn normalized(entries : Array[MemoryRegion]) -> Array[Span] raise FdtError {
  let spans : Array[Span] = []
  for entry in entries {
    if span(entry.region) is Some(item) {
      spans.push(item)
    }
  }
  spans.sort_by(fn(left, right) { left.first.compare(right.first) })
  let result : Array[Span] = []
  for item in spans {
    match result.last() {
      Some(prev) if item.first <= prev.last ||
        (prev.last < 0xffffffffffffffffUL && item.first == prev.last + 1UL) =>
        result[result.length() - 1] = {
          first: prev.first,
          last: if prev.last > item.last {
            prev.last
          } else {
            item.last
          },
        }
      _ => result.push(item)
    }
  }
  result
}

///|
fn push_region(regions : Array[Region], first : UInt64, last : UInt64) -> Unit {
  if first == 0UL && last == 0xffffffffffffffffUL {
    regions.push({ address: 0UL, size: 0x8000000000000000UL, })
    regions.push({ address: 0x8000000000000000UL, size: 0x8000000000000000UL, })
  } else {
    regions.push({ address: first, size: last - first + 1UL, })
  }
}

///|
fn subtract(ram : Array[Span], reserved : Array[Span]) -> Array[Region] {
  let result : Array[Region] = []
  let mut j = 0
  for area in ram {
    let mut start = area.first
    let mut consumed = false
    while j < reserved.length() {
      let excluded = reserved[j]
      if excluded.first > area.last {
        break
      }
      if excluded.last < start {
        j += 1
        continue
      }
      if excluded.first > start {
        push_region(result, start, excluded.first - 1UL)
      }
      if excluded.last >= area.last {
        consumed = true
        break
      }
      start = excluded.last + 1UL
      j += 1
    }
    if !consumed {
      push_region(result, start, area.last)
    }
  }
  result
}

///|
fn enabled(node : Node) -> Bool raise FdtError {
  match node.property("status") {
    None => true
    Some(value) => {
      let status = single_string(value)
      status == "okay" || status == "ok"
    }
  }
}

///|
/// Report physical RAM minus explicit DTB and reserved-memory regions.
pub fn Tree::memory_layout(self : Tree) -> MemoryLayout raise FdtError {
  let ram : Array[MemoryRegion] = []
  let reservations : Array[MemoryRegion] = []
  for name, node in self.root.children {
    if node.property("device_type") is Some(kind) &&
      single_string(kind) == "memory" &&
      enabled(node) {
      let path = "/" + name
      for region in self.regions(path) {
        ram.push({ path, region, })
      }
    }
  }
  for entry in self.reservations {
    reservations.push({
      path: "/memreserve/",
      region: { address: entry.address, size: entry.size, },
    })
  }
  if self.at("/reserved-memory") is Some(root) && enabled(root) {
    for name, node in root.children {
      if enabled(node) {
        let path = "/reserved-memory/" + name
        guard node.property("reg") is Some(_) else {
          if node.property("size") is Some(_) {
            raise Invalid("dynamic reserved-memory address is unknown: " + path)
          }
          raise Invalid("reserved-memory node requires reg or size: " + path)
        }
        for region in self.regions(path) {
          reservations.push({
            path,
            region: self.translate("/reserved-memory", region),
          })
        }
      }
    }
  }
  let available = subtract(normalized(ram), normalized(reservations))
  { ram, reservations, available, }
}

///|
fn region_json(region : Region) -> Json {
  {
    "address": Json::string(region.address.to_string()),
    "size": Json::string(region.size.to_string()),
  }
}

///|
fn memory_region_json(entry : MemoryRegion) -> Json {
  { "path": Json::string(entry.path), "region": region_json(entry.region) }
}

///|
pub fn MemoryLayout::json(self : MemoryLayout) -> Json {
  {
    "ram": Json::array(self.ram.map(memory_region_json)),
    "reservations": Json::array(self.reservations.map(memory_region_json)),
    "available": Json::array(self.available.map(region_json)),
  }
}
