///|
fn usage() -> Unit {
  println("moon-fdt inspect INPUT")
  println("moon-fdt dts INPUT")
  println("moon-fdt get INPUT NODE PROPERTY [hex|cells|strings]")
  println("moon-fdt roundtrip INPUT OUTPUT")
  println("moon-fdt overlay BASE OUTPUT PATCH [PATCH ...]")
  println("moon-fdt diff BEFORE AFTER")
  println("moon-fdt check INPUT")
  println("moon-fdt verify INPUT CONTRACT_JSON")
  println("moon-fdt import SNAPSHOT_JSON OUTPUT")
  println("moon-fdt links INPUT [AFTER]")
  println("moon-fdt memory INPUT")
  println("moon-fdt apply BASE DIFFERENCE_JSON OUTPUT")
}

///|
fn run(args : Array[String]) -> Unit raise @dt.FdtError {
  match args {
    ["inspect", input] => println(load_tree(input).json().stringify())
    ["memory", input] =>
      println(load_tree(input).memory_layout().json().stringify())
    ["dts", input] => println(load_tree(input).to_dts())
    ["roundtrip", input, output] => save_tree(output, load_tree(input))
    ["links", input] =>
      println(
        Json::array(
          load_tree(input).resource_links().map(fn(link) { link.json() }),
        ).stringify(),
      )
    ["links", before, after] =>
      println(
        @dt.compare_links(
          load_tree(before).resource_links(),
          load_tree(after).resource_links(),
        )
        .json()
        .stringify(),
      )
    ["verify", input, filename] => {
      let checks = @dt.parse_contract(load_json(filename))
      let issues = @dt.inspect_contract(load_tree(input), checks)
      print_issues(issues)
    }
    ["import", input, output] =>
      save_tree(output, @dt.tree_from_json(load_json(input)))
    ["check", input] => {
      let issues = load_tree(input).validate()
      println(Json::array(issues.map(fn(issue) { issue.json() })).stringify())
      if !issues.is_empty() {
        fail("device tree checks reported \{issues.length()} issue(s)")
      }
    }
    ["apply", base, filename, output] => {
      let changes = @dt.parse_changes(load_json(filename))
      save_tree(output, @dt.apply_changes(load_tree(base), changes))
    }
    ["diff", left, right] => {
      let before = load_tree(left)
      let after = load_tree(right)
      println(
        Json::array(@dt.diff(before, after).map(fn(change) { change.json() })).stringify(),
      )
    }
    ["get", input, path, property, .. mode] => {
      guard load_tree(input).at(path) is Some(node) &&
        node.property(property) is Some(value) else {
        raise @dt.Invalid("missing node or property")
      }
      match mode {
        [] | ["hex"] => println(@dt.bytes_hex(value))
        ["cells"] =>
          println(
            Json::array(
              @dt.cells(value).map(fn(n) { Json::number(n.to_double()) }),
            ).stringify(),
          )
        ["strings"] =>
          println(
            Json::array(@dt.string_list(value).map(fn(s) { Json::string(s) })).stringify(),
          )
        _ => raise @dt.Invalid("invalid output mode")
      }
    }
    ["overlay", base, output, first, .. rest] => {
      let mut tree = @dt.apply_overlay(load_tree(base), load_tree(first))
      for path in rest {
        tree = @dt.apply_overlay(tree, load_tree(path))
      }
      save_tree(output, tree)
    }
    [] | ["--help"] | ["-h"] => usage()
    _ => raise @dt.Invalid("invalid command; see --help")
  }
}

///|
fn main {
  let args = @env.args()
  let command : Array[String] = []
  for i in 2..<args.length() {
    command.push(args[i])
  }
  run(command) catch {
    @dt.Invalid(message) => fail(message)
  }
}

///|
fn load_json(path : String) -> Json raise @dt.FdtError {
  let response = read_node(path)
  let error = read_error(response)
  guard error == "" else { raise @dt.Invalid(error) }
  @json.parse(@utf8.decode(read_data(response))) catch {
    _ => raise @dt.Invalid("invalid JSON file")
  }
}

///|
fn print_issues(issues : Array[@dt.Issue]) -> Unit {
  println(Json::array(issues.map(fn(issue) { issue.json() })).stringify())
  if !issues.is_empty() {
    fail("device tree checks reported \{issues.length()} issue(s)")
  }
}
