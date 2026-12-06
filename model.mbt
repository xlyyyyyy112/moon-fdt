///|
#derive(Debug)
pub(all) suberror FdtError {
  Invalid(String)
}

///|
#derive(Eq, Debug)
pub(all) struct Reservation {
  address : UInt64
  size : UInt64
}

///|
pub struct Node {
  name : String
  properties : Map[String, Bytes]
  children : Map[String, Node]
}

///|
pub struct Tree {
  root : Node
  reservations : Array[Reservation]
  boot_cpu : UInt32
}

///|
pub fn Node::new(name : String) -> Node {
  { name, properties: Map([]), children: Map([]), }
}

///|
pub fn Node::name(self : Node) -> String {
  self.name
}

///|
pub fn Node::property(self : Node, name : String) -> Bytes? {
  self.properties.get(name)
}

///|
pub fn Node::child(self : Node, name : String) -> Node? {
  self.children.get(name)
}

///|
pub fn Node::property_names(self : Node) -> Array[String] {
  self.properties.keys().collect()
}

///|
pub fn Node::child_names(self : Node) -> Array[String] {
  self.children.keys().collect()
}

///|
fn name_valid(name : String) -> Bool {
  !name.is_empty() && !name.contains("/") && !name.contains("\u0000")
}

///|
pub fn Node::set(
  self : Node,
  name : String,
  value : Bytes,
) -> Unit raise FdtError {
  guard name_valid(name) else { raise Invalid("invalid property name") }
  self.properties.set(name, value)
}

///|
pub fn Node::add(self : Node, child : Node) -> Unit raise FdtError {
  guard name_valid(child.name) && !self.children.contains(child.name) else {
    raise Invalid("invalid or duplicate child name")
  }
  guard !contains_node(child, self, 0) else {
    raise Invalid("cannot attach a node to itself or its descendants")
  }
  self.children.set(child.name, child)
}

///|
pub fn Tree::new(
  reservations~ : Array[Reservation] = [],
  boot_cpu~ : UInt32 = 0U,
) -> Tree {
  { root: Node::new(""), reservations: reservations.copy(), boot_cpu, }
}

///|
pub fn Tree::root(self : Tree) -> Node {
  self.root
}

///|
pub fn Tree::reservations(self : Tree) -> Array[Reservation] {
  self.reservations.copy()
}

///|
pub fn Tree::boot_cpu(self : Tree) -> UInt32 {
  self.boot_cpu
}

///|
pub fn Tree::at(self : Tree, path : String) -> Node? {
  if path == "/" {
    return Some(self.root)
  }
  let parts = path.split("/").collect()
  if parts.length() < 2 || parts[0].to_owned() != "" {
    return None
  }
  let mut current = self.root
  for i in 1..<parts.length() {
    guard current.child(parts[i].to_owned()) is Some(child) else { return None }
    current = child
  }
  Some(current)
}

///|
fn clone_tree(tree : Tree) -> Tree raise FdtError {
  {
    root: clone_node(tree.root, 0),
    reservations: tree.reservations.copy(),
    boot_cpu: tree.boot_cpu,
  }
}

///|
fn clone_node(source : Node, depth : Int32) -> Node raise FdtError {
  guard depth < 256 else { raise Invalid("tree nesting limit") }
  let copy = Node::new(source.name)
  for name, value in source.properties {
    copy.properties.set(name, value)
  }
  for name, child in source.children {
    copy.children.set(name, clone_node(child, depth + 1))
  }
  copy
}

///|
fn contains_node(
  node : Node,
  target : Node,
  depth : Int32,
) -> Bool raise FdtError {
  guard depth < 256 else { raise Invalid("tree nesting limit") }
  if physical_equal(node, target) {
    return true
  }
  for _, child in node.children {
    if contains_node(child, target, depth + 1) {
      return true
    }
  }
  false
}
