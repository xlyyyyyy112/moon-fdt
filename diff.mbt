///|
#derive(Eq, Debug)
pub(all) enum ChangeKind {
  Added
  Removed
  Modified
}

///|
#derive(Eq, Debug)
pub(all) struct Change {
  kind : ChangeKind
  path : String
  property : String?
  before : Bytes?
  after : Bytes?
}

///|
pub fn diff(before : Tree, after : Tree) -> Array[Change] {
  let changes : Array[Change] = []
  diff_node(Some(before.root), Some(after.root), "/", changes)
  changes
}

///|
fn diff_node(
  before : Node?,
  after : Node?,
  path : String,
  changes : Array[Change],
) -> Unit {
  let (left, right) = match (before, after) {
    (Some(left), Some(right)) => (left, right)
    (None, Some(right)) => {
      changes.push({
        kind: Added,
        path,
        property: None,
        before: None,
        after: None,
      })
      (Node::new(""), right)
    }
    (Some(left), None) => {
      changes.push({
        kind: Removed,
        path,
        property: None,
        before: None,
        after: None,
      })
      (left, Node::new(""))
    }
    (None, None) => return
  }
  let names = left.property_names()
  for name in right.property_names() {
    if !left.properties.contains(name) {
      names.push(name)
    }
  }
  names.sort()
  for name in names {
    let before = left.property(name)
    let after = right.property(name)
    if before != after {
      let kind = if before is None {
        Added
      } else if after is None {
        Removed
      } else {
        Modified
      }
      changes.push({ kind, path, property: Some(name), before, after, })
    }
  }
  let names = left.child_names()
  for name in right.child_names() {
    if !left.children.contains(name) {
      names.push(name)
    }
  }
  names.sort()
  for name in names {
    diff_node(
      left.child(name),
      right.child(name),
      child_path(path, name),
      changes,
    )
  }
}
