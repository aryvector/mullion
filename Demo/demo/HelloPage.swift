import Mullion

/// The small window of the spec's first section, as an app's first lines make it. Its start is the one the
/// budget "start to first frame" times.
@MainActor struct HelloPage {
    let name = Value("")
    let line = Value("type a name, then press return")

    var window: Window {
        Window("hello", width: DemoData.helloWidth) {
            Heading("say hello")
            TextField("your name", text: name)
            Button("greet", style: .main, key: .return) { [name, line] in
                line.value = "hello, \(name.value)"
            }
        } status: {
            Text(line)
        }
    }
}
