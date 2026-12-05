///|
pub fn cells(value : Bytes) -> Array[UInt32] raise FdtError {
  guard value.length() % 4 == 0 else { raise Invalid("misaligned cell array") }
  let result : Array[UInt32] = []
  for i in 0..<(value.length() / 4) {
    result.push(u32(value, i * 4))
  }
  result
}

///|
pub fn string_list(value : Bytes) -> Array[String] raise FdtError {
  let result : Array[String] = []
  let mut at = 0
  while at < value.length() {
    let (item, end) = cstring(value, at, value.length())
    result.push(item)
    at = end
  }
  result
}

///|
pub fn encode_cells(value : Array[UInt32]) -> Bytes {
  let result : Array[Byte] = []
  for item in value {
    push_u32(result, item)
  }
  Bytes::from_array(result)
}

///|
pub fn encode_strings(value : Array[String]) -> Bytes raise FdtError {
  let result : Array[Byte] = []
  for item in value {
    guard !item.contains("\u0000") else { raise Invalid("string contains NUL") }
    push_bytes(result, @utf8.encode(item))
    result.push(b'\x00')
  }
  Bytes::from_array(result)
}

///|
pub fn bytes_hex(value : Bytes) -> String {
  let digits = "0123456789abcdef"
  let buffer = StringBuilder()
  for item in value {
    let n = item.to_int()
    buffer.write_char(digits[n / 16].to_int().unsafe_to_char())
    buffer.write_char(digits[n % 16].to_int().unsafe_to_char())
  }
  buffer.to_string()
}
