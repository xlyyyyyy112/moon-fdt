///|
fn required_field(
  fields : Map[String, Json],
  name : String,
) -> Json raise FdtError {
  guard fields.get(name) is Some(value) else {
    raise Invalid("missing field: " + name)
  }
  value
}

///|
fn object_fields(
  value : Json,
  name : String,
) -> Map[String, Json] raise FdtError {
  guard value is Object(fields) else {
    raise Invalid("expected object: " + name)
  }
  fields
}

///|
fn array_field(
  fields : Map[String, Json],
  name : String,
) -> Array[Json] raise FdtError {
  guard required_field(fields, name) is Array(items) else {
    raise Invalid("expected array: " + name)
  }
  items
}

///|
fn json_uint(value : Json, field : String) -> UInt32 raise FdtError {
  guard value is Number(number, ..) && number >= 0.0 && number <= 4294967295.0 else {
    raise Invalid("expected unsigned 32-bit integer: " + field)
  }
  let n = number.to_uint()
  guard n.to_double() == number else {
    raise Invalid("non-integral number: " + field)
  }
  n
}

///|
fn decimal64(text : String) -> UInt64 raise FdtError {
  guard !text.is_empty() else { raise Invalid("empty unsigned 64-bit integer") }
  let mut value = 0UL
  for c in text {
    guard c >= '0' && c <= '9' else { raise Invalid("invalid decimal integer") }
    let digit = (c.to_int() - 48).to_uint64()
    guard value <= (0xffffffffffffffffUL - digit) / 10UL else {
      raise Invalid("decimal integer exceeds 64 bits")
    }
    value = value * 10UL + digit
  }
  value
}

///|
fn parse_snapshot_node(
  name : String,
  value : Json,
  depth : Int32,
) -> Node raise FdtError {
  guard depth < 256 else { raise Invalid("snapshot nesting limit") }
  let fields = object_fields(value, name)
  let properties = object_fields(
    required_field(fields, "properties"),
    "properties",
  )
  let children = object_fields(required_field(fields, "children"), "children")
  let node = Node::new(name)
  for key, raw in properties {
    guard raw is String(hex) else {
      raise Invalid("non-string snapshot property: " + key)
    }
    node.set(key, parse_hex(hex))
  }
  for key, child in children {
    node.add(parse_snapshot_node(key, child, depth + 1))
  }
  node
}

///|
/// Import the lossless JSON form produced by Tree::json.
pub fn tree_from_json(value : Json) -> Tree raise FdtError {
  let fields = object_fields(value, "snapshot")
  let boot_cpu = json_uint(required_field(fields, "boot_cpu"), "boot_cpu")
  let root = parse_snapshot_node("", required_field(fields, "root"), 0)
  let reservations : Array[Reservation] = []
  for item in array_field(fields, "reservations") {
    let fields = object_fields(item, "reservation")
    let address = decimal64(required_string(fields, "address"))
    let size = decimal64(required_string(fields, "size"))
    guard address != 0UL || size != 0UL else {
      raise Invalid("invalid zero reservation")
    }
    reservations.push({ address, size, })
  }
  { root, reservations, boot_cpu, }
}
