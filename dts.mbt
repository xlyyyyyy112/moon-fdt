///|
fn dts_name_char(c : Char, property : Bool) -> Bool {
  (c >= 'a' && c <= 'z') ||
  (c >= 'A' && c <= 'Z') ||
  (c >= '0' && c <= '9') ||
  c == ',' ||
  c == '.' ||
  c == '_' ||
  c == '+' ||
  c == '-' ||
  (if property { c == '#' || c == '?' } else { c == '@' })
}

///|
fn check_dts_name(name : String, property : Bool) -> Unit raise FdtError {
  guard !name.is_empty() else { raise Invalid("empty DTS identifier") }
  for c in name {
    guard dts_name_char(c, property) else {
      raise Invalid("cannot print DTS identifier: " + name)
    }
  }
}

///|
fn indent(builder : StringBuilder, depth : Int32) -> Unit {
  for _ in 0..<depth {
    builder.write_string("    ")
  }
}

///|
fn dts_bytes(builder : StringBuilder, value : Bytes) -> Unit {
  let digits = "0123456789abcdef"
  builder.write_string(" = [")
  let mut first = true
  for byte in value {
    if !first {
      builder.write_char(' ')
    }
    first = false
    let n = byte.to_int()
    builder.write_char(digits[n / 16].to_int().unsafe_to_char())
    builder.write_char(digits[n % 16].to_int().unsafe_to_char())
  }
  builder.write_char(']')
}

///|
fn write_dts(
  node : Node,
  builder : StringBuilder,
  depth : Int32,
) -> Unit raise FdtError {
  guard depth < 256 else { raise Invalid("tree nesting limit") }
  indent(builder, depth)
  if depth == 0 {
    builder.write_char('/')
  } else {
    check_dts_name(node.name, false)
    builder.write_string(node.name)
  }
  builder.write_string(" {\n")
  for name, value in node.properties {
    check_dts_name(name, true)
    indent(builder, depth + 1)
    builder.write_string(name)
    if !value.is_empty() {
      dts_bytes(builder, value)
    }
    builder.write_string(";\n")
  }
  for _, child in node.children {
    write_dts(child, builder, depth + 1)
  }
  indent(builder, depth)
  builder.write_string("};\n")
}

///|
/// Emit DTS with byte-exact properties. Pass boot_cpu to dtc using -b when needed.
pub fn Tree::to_dts(self : Tree) -> String raise FdtError {
  let builder = StringBuilder()
  builder.write_string("/dts-v1/;\n")
  for entry in self.reservations {
    builder.write_string("/memreserve/ \{entry.address} \{entry.size};\n")
  }
  builder.write_char('\n')
  write_dts(self.root, builder, 0)
  builder.to_string()
}
