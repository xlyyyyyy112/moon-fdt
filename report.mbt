///|
fn property_json(node : Node) -> Json {
  let values : Map[String, Json] = Map([])
  let names = node.property_names()
  names.sort()
  for name in names {
    if node.property(name) is Some(value) {
      values.set(name, Json::string(bytes_hex(value)))
    }
  }
  Json::object(values)
}

///|
fn node_json(node : Node) -> Json {
  let children : Map[String, Json] = Map([])
  let names = node.child_names()
  names.sort()
  for name in names {
    if node.child(name) is Some(child) {
      children.set(name, node_json(child))
    }
  }
  { "properties": property_json(node), "children": Json::object(children) }
}

///|
pub fn Tree::json(self : Tree) -> Json {
  {
    "boot_cpu": Json::number(self.boot_cpu.to_double()),
    "reservations": Json::array(
      self.reservations.map(fn(entry) {
        {
          "address": Json::string(entry.address.to_string()),
          "size": Json::string(entry.size.to_string()),
        }
      }),
    ),
    "root": node_json(self.root),
  }
}

///|
fn optional_hex(value : Bytes?) -> Json {
  match value {
    Some(value) => Json::string(bytes_hex(value))
    None => Json::null()
  }
}

///|
pub fn Change::json(self : Change) -> Json {
  let kind = match self.kind {
    Added => "added"
    Removed => "removed"
    Modified => "modified"
  }
  {
    "kind": Json::string(kind),
    "path": Json::string(self.path),
    "property": match self.property {
      Some(name) => Json::string(name)
      None => Json::null()
    },
    "before": optional_hex(self.before),
    "after": optional_hex(self.after),
  }
}
