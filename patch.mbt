///|
/// Replay the result of diff on an independent copy and check each prior value.
pub fn apply_changes(
  base : Tree,
  changes : Array[Change],
) -> Tree raise FdtError {
  let updated = decode(encode(base))
  let pending : Array[String] = []
  for change in changes {
    match change.property {
      Some(name) => change_property(updated, name, change)
      None =>
        match change.kind {
          Added => add_node(updated, change)
          Removed => pending.push(change.path)
          Modified => raise Invalid("node modifications must name a property")
        }
    }
  }
  // A removed node appears before its descendants in the difference report.
  for i in 0..<pending.length() {
    remove_empty_node(updated, pending[pending.length() - 1 - i])
  }
  ignore(encode(updated))
  updated
}

///|
fn add_node(tree : Tree, change : Change) -> Unit raise FdtError {
  guard parent_path(change.path) is Some(parent) &&
    tree.at(parent) is Some(node) &&
    tree.at(change.path) is None else {
    raise Invalid("cannot add node: " + change.path)
  }
  let parts = change.path.split("/").collect()
  node.add(Node::new(parts[parts.length() - 1].to_owned()))
}

///|
fn remove_empty_node(tree : Tree, path : String) -> Unit raise FdtError {
  guard parent_path(path) is Some(parent) &&
    tree.at(parent) is Some(node) &&
    tree.at(path) is Some(child) &&
    child.children.is_empty() &&
    child.properties.is_empty() else {
    raise Invalid("cannot safely remove node: " + path)
  }
  node.children.remove(child.name)
}

///|
fn change_property(
  tree : Tree,
  name : String,
  change : Change,
) -> Unit raise FdtError {
  guard tree.at(change.path) is Some(node) &&
    node.property(name) == change.before else {
    raise Invalid(
      "property has changed since diff: " + change.path + "/" + name,
    )
  }
  match (change.kind, change.before, change.after) {
    (Added, None, Some(value)) | (Modified, Some(_), Some(value)) =>
      node.set(name, value)
    (Removed, Some(_), None) => node.properties.remove(name)
    _ => raise Invalid("inconsistent property change")
  }
}
