///|
#external
type ReadResponse

///|
extern "js" fn read_node(path : String) -> ReadResponse =
  #| (path) => {
  #|   const fs = require("node:fs");
  #|   try {
  #|     const fd = fs.openSync(path, "r");
  #|     try {
  #|       const stat = fs.fstatSync(fd);
  #|       if (!stat.isFile() || stat.size > 67108864) throw new Error("expected regular input at most 64 MiB");
  #|       const data = Buffer.alloc(stat.size);
  #|       let offset = 0;
  #|       while (offset < data.length) {
  #|         const count = fs.readSync(fd, data, offset, data.length - offset, offset);
  #|         if (!count) throw new Error("file changed while reading");
  #|         offset += count;
  #|       }
  #|       return { data, error: "" };
  #|     } finally { fs.closeSync(fd); }
  #|   } catch (err) { return { error: String(err.message) }; }
  #| }

///|
extern "js" fn read_error(response : ReadResponse) -> String =
  #| (response) => response.error

///|
extern "js" fn read_data(response : ReadResponse) -> Bytes =
  #| (response) => response.data

///|
extern "js" fn write_node(path : String, data : Bytes) -> String =
  #| (path, data) => {
  #|   const fs = require("node:fs");
  #|   let created = false;
  #|   try {
  #|     const fd = fs.openSync(path, "wx");
  #|     created = true;
  #|     try { fs.writeFileSync(fd, data); }
  #|     finally { fs.closeSync(fd); }
  #|     return "";
  #|   } catch (err) {
  #|     if (created) {
  #|       try { fs.unlinkSync(path); } catch (_) {}
  #|     }
  #|     return String(err.message);
  #|   }
  #| }

///|
extern "js" fn fail(message : String) -> Unit =
  #| (message) => { console.error(message); process.exitCode = 2; }

///|
fn load_tree(path : String) -> @dt.Tree raise @dt.FdtError {
  let response = read_node(path)
  let error = read_error(response)
  guard error == "" else { raise @dt.Invalid(error) }
  @dt.decode(read_data(response))
}

///|
fn save_tree(path : String, tree : @dt.Tree) -> Unit raise @dt.FdtError {
  let error = write_node(path, @dt.encode(tree))
  guard error == "" else { raise @dt.Invalid(error) }
}
