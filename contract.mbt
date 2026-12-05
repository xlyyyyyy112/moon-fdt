///|
#derive(Eq, Debug)
pub(all) enum Expectation {
  NodeExists(String)
  NodeAbsent(String)
  HasProperty(String, String)
  PropertyEquals(String, String, Bytes)
  RegionEquals(String, Int32, Region)
  HasCompatible(String, String)
  LinkedTo(String, String, String)
}

///|
fn read_contract_item(fields : Map[String, Json]) -> Expectation raise FdtError {
  let path = required_string(fields, "path")
  guard path.has_prefix("/") else {
    raise Invalid("contract path must be absolute")
  }
  match required_string(fields, "kind") {
    "exists" => NodeExists(path)
    "absent" => NodeAbsent(path)
    "has-property" => HasProperty(path, required_string(fields, "property"))
    "bytes" =>
      PropertyEquals(
        path,
        required_string(fields, "property"),
        parse_hex(required_string(fields, "hex")),
      )
    "compatible" => HasCompatible(path, required_string(fields, "value"))
    "link" =>
      LinkedTo(
        path,
        required_string(fields, "property"),
        required_string(fields, "provider"),
      )
    "region" => {
      let index = json_uint(required_field(fields, "index"), "index")
      guard index <= 0x7fffffffU else {
        raise Invalid("region index is too large")
      }
      let address = decimal64(required_string(fields, "address"))
      let size = decimal64(required_string(fields, "size"))
      RegionEquals(path, index.reinterpret_as_int(), { address, size, })
    }
    _ => raise Invalid("unknown contract expectation")
  }
}

///|
pub fn parse_contract(value : Json) -> Array[Expectation] raise FdtError {
  let fields = object_fields(value, "contract")
  let version = json_uint(required_field(fields, "version"), "version")
  guard version == 1U else { raise Invalid("unsupported contract version") }
  let result : Array[Expectation] = []
  for rule in array_field(fields, "checks") {
    result.push(read_contract_item(object_fields(rule, "check")))
  }
  result
}

///|
fn infer_provider_cell(property : String) -> String raise FdtError {
  for item in known_references() {
    if item.0 == property {
      return item.1
    }
  }
  raise Invalid("unsupported link property: " + property)
}

///|
fn node_value(tree : Tree, path : String, name : String) -> Bytes? {
  match tree.at(path) {
    Some(node) => node.property(name)
    None => None
  }
}

///|
fn expect(tree : Tree, check : Expectation) -> Issue? raise FdtError {
  match check {
    NodeExists(path) =>
      if tree.at(path) is None {
        Some({ path, property: None, message: "expected node to exist", })
      } else {
        None
      }
    NodeAbsent(path) =>
      if tree.at(path) is Some(_) {
        Some({ path, property: None, message: "expected node to be absent", })
      } else {
        None
      }
    HasProperty(path, name) =>
      if node_value(tree, path, name) is None {
        Some({
          path,
          property: Some(name),
          message: "expected property to exist",
        })
      } else {
        None
      }
    PropertyEquals(path, name, value) =>
      if node_value(tree, path, name) != Some(value) {
        Some({
          path,
          property: Some(name),
          message: "property differs from expected bytes",
        })
      } else {
        None
      }
    HasCompatible(path, value) =>
      if node_value(tree, path, "compatible") is Some(bytes) &&
        string_list(bytes).contains(value) {
        None
      } else {
        Some({
          path,
          property: Some("compatible"),
          message: "missing compatible value " + value,
        })
      }
    RegionEquals(path, index, value) => {
      let regions = tree.regions(path)
      if index < 0 || index >= regions.length() || regions[index] != value {
        Some({
          path,
          property: Some("reg"),
          message: "region differs at index \{index}",
        })
      } else {
        None
      }
    }
    LinkedTo(path, name, target) => {
      let links = tree.references(path, name, infer_provider_cell(name))
      if links.any(fn(link) { link.provider == target }) {
        None
      } else {
        Some({
          path,
          property: Some(name),
          message: "missing link to " + target,
        })
      }
    }
  }
}

///|
fn expectation_path(check : Expectation) -> String {
  match check {
    NodeExists(path)
    | NodeAbsent(path)
    | HasProperty(path, _)
    | PropertyEquals(path, _, _)
    | RegionEquals(path, _, _)
    | HasCompatible(path, _)
    | LinkedTo(path, _, _) => path
  }
}

///|
/// Evaluate every explicit contract rule, including those with malformed input data.
pub fn inspect_contract(
  tree : Tree,
  checks : Array[Expectation],
) -> Array[Issue] {
  let issues : Array[Issue] = []
  for check in checks {
    let result = expect(tree, check) catch {
      Invalid(message) =>
        Some({ path: expectation_path(check), property: None, message, })
    }
    if result is Some(problem) {
      issues.push(problem)
    }
  }
  issues
}
