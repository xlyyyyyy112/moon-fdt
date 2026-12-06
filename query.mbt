///|
#derive(Eq, Debug)
pub(all) struct LocatedNode {
  path : String
  name : String
}

///|
fn visit_nodes(
  node : Node,
  path : String,
  visit : (Node, String) -> Unit raise FdtError,
  depth : Int32,
) -> Unit raise FdtError {
  guard depth < 256 else { raise Invalid("tree nesting limit") }
  visit(node, path)
  let names = node.child_names()
  names.sort()
  for name in names {
    if (depth != 0 || !overlay_metadata(name)) &&
      node.child(name) is Some(child) {
      visit_nodes(child, child_path(path, name), visit, depth + 1)
    }
  }
}

///|
pub fn Tree::compatible_nodes(
  self : Tree,
  compatible : String,
) -> Array[LocatedNode] raise FdtError {
  let matches : Array[LocatedNode] = []
  visit_nodes(
    self.root,
    "/",
    fn(node : Node, path : String) -> Unit raise FdtError {
      if node.property("compatible") is Some(value) &&
        string_list(value).contains(compatible) {
        matches.push({ path, name: node.name, })
      }
    },
    0,
  )
  matches
}

///|
pub fn Tree::resolve_alias(
  self : Tree,
  name : String,
) -> String? raise FdtError {
  guard self.at("/aliases") is Some(aliases) &&
    aliases.property(name) is Some(raw) else {
    return None
  }
  let path = single_string(raw)
  guard self.at(path) is Some(_) else {
    raise Invalid("dangling alias: " + name)
  }
  Some(path)
}

///|
pub fn Tree::phandles(self : Tree) -> Map[UInt32, String] raise FdtError {
  let index : Map[UInt32, String] = Map([])
  visit_nodes(
    self.root,
    "/",
    fn(node : Node, path : String) -> Unit raise FdtError {
      if read_handle(node) is Some(id) {
        guard !index.contains(id) else {
          raise Invalid("duplicate phandle at " + path)
        }
        index.set(id, path)
      }
    },
    0,
  )
  index
}
