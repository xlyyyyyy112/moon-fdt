///|
#derive(Eq, Debug)
pub(all) struct Issue {
  path : String
  property : String?
  message : String
}

///|
fn issue(
  issues : Array[Issue],
  path : String,
  property : String,
  message : String,
) -> Unit {
  issues.push({ path, property: Some(property), message, })
}

///|
/// Audit semantically recognizable references and values without requiring a board schema.
pub fn Tree::validate(self : Tree) -> Array[Issue] raise FdtError {
  let issues : Array[Issue] = []
  let handles : Map[UInt32, String] = Map([])
  visit_nodes(
    self.root,
    "/",
    fn(node : Node, path : String) -> Unit {
      audit_handle(node, path, handles, issues)
      audit_text(node, path, issues)
      audit_cell_properties(node, path, issues)
    },
    0,
  )
  audit_paths(self, "aliases", issues)
  audit_paths(self, "__symbols__", issues)
  audit_reservations(self, issues)
  issues
}

///|
fn audit_handle(
  node : Node,
  path : String,
  handles : Map[UInt32, String],
  issues : Array[Issue],
) -> Unit {
  let identifier = read_handle(node) catch {
    Invalid(message) => {
      issue(issues, path, "phandle", message)
      return
    }
  }
  if identifier is Some(id) {
    match handles.get(id) {
      Some(first) =>
        issue(
          issues,
          path,
          "phandle",
          "duplicate phandle also used by " + first,
        )
      None => handles.set(id, path)
    }
  }
}

///|
fn audit_text(node : Node, path : String, issues : Array[Issue]) -> Unit {
  if node.property("compatible") is Some(raw) {
    let list = string_list(raw) catch {
      Invalid(message) => {
        issue(issues, path, "compatible", message)
        []
      }
    }
    if raw.is_empty() || list.contains("") {
      issue(issues, path, "compatible", "expected non-empty compatible strings")
    }
  }
  if node.property("status") is Some(raw) {
    ignore(single_string(raw)) catch {
      Invalid(message) => issue(issues, path, "status", message)
    }
  }
}

///|
fn audit_cell_properties(
  node : Node,
  path : String,
  issues : Array[Issue],
) -> Unit {
  for name in ["#address-cells", "#size-cells", "#interrupt-cells"] {
    if node.property(name) is Some(raw) && raw.length() != 4 {
      issue(issues, path, name, "expected exactly one 32-bit cell")
    }
  }
  for name in ["reg", "ranges", "dma-ranges", "interrupts"] {
    if node.property(name) is Some(raw) && raw.length() % 4 != 0 {
      issue(issues, path, name, "property length is not a multiple of four")
    }
  }
}

///|
fn audit_paths(tree : Tree, name : String, issues : Array[Issue]) -> Unit {
  let path = "/" + name
  if tree.at(path) is Some(node) {
    let names = node.property_names()
    names.sort()
    for label in names {
      if node.property(label) is Some(value) {
        let target = single_string(value) catch {
          Invalid(message) => {
            issue(issues, path, label, message)
            continue
          }
        }
        if tree.at(target) is None {
          issue(issues, path, label, "target path does not exist: " + target)
        }
      }
    }
  }
}

///|
fn audit_reservations(tree : Tree, issues : Array[Issue]) -> Unit {
  for i, entry in tree.reservations {
    if entry.size != 0UL &&
      entry.size - 1UL > 0xffffffffffffffffUL - entry.address {
      issues.push({
        path: "/",
        property: None,
        message: "reservation \{i} exceeds the address space",
      })
    }
  }
}

///|
pub fn Issue::json(self : Issue) -> Json {
  {
    "path": Json::string(self.path),
    "property": match self.property {
      Some(value) => Json::string(value)
      None => Json::null()
    },
    "message": Json::string(self.message),
  }
}
