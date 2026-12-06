///|
#derive(Eq, Hash, Debug)
pub(all) struct Reference {
  consumer : String
  property : String
  provider : String
  arguments : Array[UInt32]
}

///|
fn provider_width(node : Node, property : String) -> Int32 raise FdtError {
  guard node.property(property) is Some(raw) else {
    raise Invalid("provider is missing " + property)
  }
  let number = cell(raw)
  guard number <= 32U else { raise Invalid("too many provider argument cells") }
  number.reinterpret_as_int()
}

///|
fn references_for(
  tree : Tree,
  consumer : String,
  property : String,
  bytes : Bytes,
  provider_property : String,
  paths : Map[UInt32, String],
) -> Array[Reference] raise FdtError {
  let words = cells(bytes)
  let result : Array[Reference] = []
  let mut i = 0
  while i < words.length() {
    let handle = words[i]
    i += 1
    // A zero phandle denotes a missing entry in a phandle array.
    if handle == 0U {
      continue
    }
    guard paths.get(handle) is Some(provider) && tree.at(provider) is Some(node) else {
      raise Invalid("missing provider for " + consumer + ":" + property)
    }
    let width = provider_width(node, provider_property)
    guard width <= words.length() - i else {
      raise Invalid("incomplete reference for " + consumer + ":" + property)
    }
    result.push({
      consumer,
      property,
      provider,
      arguments: words[i:i + width].to_owned(),
    })
    i += width
  }
  result
}

///|
/// Resolve a phandle-array property using the named provider cell count.
pub fn Tree::references(
  self : Tree,
  path : String,
  property : String,
  provider_property : String,
) -> Array[Reference] raise FdtError {
  guard self.at(path) is Some(node) else {
    raise Invalid("missing consumer: " + path)
  }
  guard node.property(property) is Some(bytes) else { return [] }
  references_for(
    self,
    path,
    property,
    bytes,
    provider_property,
    self.phandles(),
  )
}

///|
fn known_references() -> Array[(String, String)] {
  [
    ("clocks", "#clock-cells"),
    ("resets", "#reset-cells"),
    ("phys", "#phy-cells"),
    ("dmas", "#dma-cells"),
    ("iommus", "#iommu-cells"),
    ("mboxes", "#mbox-cells"),
    ("power-domains", "#power-domain-cells"),
    ("pwms", "#pwm-cells"),
    ("interrupts-extended", "#interrupt-cells"),
  ]
}

///|
/// Enumerate links for common provider bindings. The compiler preserves all other data.
pub fn Tree::resource_links(self : Tree) -> Array[Reference] raise FdtError {
  let paths = self.phandles()
  let bindings = known_references()
  let output : Array[Reference] = []
  visit_nodes(
    self.root,
    "/",
    fn(node : Node, path : String) -> Unit raise FdtError {
      for binding in bindings {
        if node.property(binding.0) is Some(bytes) {
          for
            reference in references_for(
              self,
              path,
              binding.0,
              bytes,
              binding.1,
              paths,
            ) {
            output.push(reference)
          }
        }
      }
    },
    0,
  )
  output
}

///|
pub fn Reference::json(self : Reference) -> Json {
  {
    "consumer": Json::string(self.consumer),
    "property": Json::string(self.property),
    "provider": Json::string(self.provider),
    "arguments": Json::array(
      self.arguments.map(fn(arg) { Json::number(arg.to_double()) }),
    ),
  }
}

///|
#derive(Eq, Debug)
pub(all) struct LinkChanges {
  added : Array[Reference]
  removed : Array[Reference]
}

///|
/// Compare links as a multiset to preserve repeated references.
pub fn compare_links(
  before : Array[Reference],
  after : Array[Reference],
) -> LinkChanges {
  {
    added: unmatched_links(after, before),
    removed: unmatched_links(before, after),
  }
}

///|
fn unmatched_links(
  links : Array[Reference],
  other : Array[Reference],
) -> Array[Reference] {
  let counts : Map[Reference, Int32] = Map([])
  for link in other {
    counts.set(link, counts.get_or_default(link, 0) + 1)
  }
  let unmatched : Array[Reference] = []
  for link in links {
    let available = counts.get_or_default(link, 0)
    if available == 0 {
      unmatched.push(link)
    } else {
      counts.set(link, available - 1)
    }
  }
  unmatched
}

///|
pub fn LinkChanges::json(self : LinkChanges) -> Json {
  {
    "added": Json::array(self.added.map(fn(link) { link.json() })),
    "removed": Json::array(self.removed.map(fn(link) { link.json() })),
  }
}
