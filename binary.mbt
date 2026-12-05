///|
fn u32(data : Bytes, at : Int32) -> UInt32 {
  let mut result = 0U
  for i in at..<(at + 4) {
    result = (result << 8) | data[i].to_uint()
  }
  result
}

///|
fn u64(data : Bytes, at : Int32) -> UInt64 {
  (u32(data, at).to_uint64() << 32) | u32(data, at + 4).to_uint64()
}

///|
fn push_u32(out : Array[Byte], value : UInt32) -> Unit {
  for shift in [24, 16, 8, 0] {
    out.push((value >> shift).to_byte())
  }
}

///|
fn push_u64(out : Array[Byte], value : UInt64) -> Unit {
  push_u32(out, (value >> 32).to_uint())
  push_u32(out, value.to_uint())
}

///|
fn push_bytes(out : Array[Byte], value : Bytes) -> Unit {
  for byte in value {
    out.push(byte)
  }
}

///|
fn pad4(out : Array[Byte]) -> Unit {
  while out.length() % 4 != 0 {
    out.push(b'\x00')
  }
}

///|
fn span_end(
  start : Int32,
  size : UInt32,
  limit : Int32,
) -> Int32 raise FdtError {
  guard start >= 0 &&
    start <= limit &&
    size <= (limit - start).reinterpret_as_uint() else {
    raise Invalid("binary range outside enclosing block")
  }
  start + size.reinterpret_as_int()
}

///|
fn cstring(
  data : Bytes,
  start : Int32,
  limit : Int32,
) -> (String, Int32) raise FdtError {
  let mut at = start
  while at < limit && data[at] != b'\x00' {
    at += 1
  }
  guard start >= 0 && at < limit else { raise Invalid("unterminated string") }
  let name = @utf8.decode(data[start:at]) catch {
    _ => raise Invalid("invalid UTF-8 in a name or reference")
  }
  (name, at + 1)
}
