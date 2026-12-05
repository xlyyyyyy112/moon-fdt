///|
fn hex_digit(code : Int32) -> Int32 raise FdtError {
  if code >= 48 && code <= 57 {
    code - 48
  } else if code >= 97 && code <= 102 {
    code - 87
  } else if code >= 65 && code <= 70 {
    code - 55
  } else {
    raise Invalid("invalid hexadecimal digit")
  }
}

///|
pub fn parse_hex(text : String) -> Bytes raise FdtError {
  guard text.length() % 2 == 0 else { raise Invalid("odd hexadecimal length") }
  let out : Array[Byte] = []
  for i in 0..<(text.length() / 2) {
    let left = hex_digit(text[i * 2].to_int())
    let right = hex_digit(text[i * 2 + 1].to_int())
    out.push((16 * left + right).to_byte())
  }
  Bytes::from_array(out)
}

///|
fn required_string(
  fields : Map[String, Json],
  name : String,
) -> String raise FdtError {
  guard fields.get(name) is Some(String(value)) else {
    raise Invalid("missing string field: " + name)
  }
  value
}

///|
fn optional_bytes(
  fields : Map[String, Json],
  name : String,
) -> Bytes? raise FdtError {
  match fields.get(name) {
    Some(Null) => None
    Some(String(value)) => Some(parse_hex(value))
    _ => raise Invalid("expected a hex string or null: " + name)
  }
}

///|
pub fn parse_changes(value : Json) -> Array[Change] raise FdtError {
  guard value is Array(entries) else {
    raise Invalid("expected an array of changes")
  }
  let changes : Array[Change] = []
  for entry in entries {
    guard entry is Object(fields) else { raise Invalid("invalid change entry") }
    let kind = match required_string(fields, "kind") {
      "added" => Added
      "removed" => Removed
      "modified" => Modified
      _ => raise Invalid("unknown change kind")
    }
    let path = required_string(fields, "path")
    let property = match fields.get("property") {
      Some(Null) => None
      Some(String(name)) if name_valid(name) => Some(name)
      _ => raise Invalid("invalid change property name")
    }
    let before = optional_bytes(fields, "before")
    let after = optional_bytes(fields, "after")
    if property is None && (before is Some(_) || after is Some(_)) {
      raise Invalid("node change cannot carry property values")
    }
    changes.push({ kind, path, property, before, after, })
  }
  changes
}
