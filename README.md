# Mullion

Build macOS apps in Swift with a few lines per window. Mullion draws the controls, applies the theme, and handles the
keyboard and the screen reader.

<img src="docs/samples/timer.png" width="250" alt="A kitchen timer in cream and tomato red, with a round dial that reads 25:00."> <img src="docs/samples/habits.png" width="330" alt="A week of habits in soft greens, a grid of squares with ticks."> <img src="docs/samples/console.png" width="430" alt="A text console in amber on black, with square window buttons.">

It is for apps with a look of their own. For an app that should look like Apple's, or run on an iPhone, use SwiftUI.

## What you get

- **Controls:** buttons, fields, sliders, switches, menus, lists, trees and tables
- **Themes:** dark and light are included, and your own is one short text file
- **Keys:** any action can have one, and users can change them
- **Command search:** users find an action by typing its name
- **Panels:** users can move, fold, stack and float them
- **Undo and VoiceOver support:** built in
- **Small footprint:** an idle window uses next to no processor time, and there are no other packages to install

## Quick start

You need macOS 27 and Xcode with Swift 6.2 or newer.

```
git clone https://github.com/aryvector/mullion.git
cd mullion
swift run --package-path Samples/timer
```

This opens the kitchen timer from the picture. `swift run demo` shows every control.

## Example

```swift
import Mullion

@main
struct Hello: App {
    let name = Value("")
    let line = Value("type a name, then press return")

    var window: Window {
        Window("hello", width: 360) {
            Heading("say hello")
            TextField("your name", text: name)
            Button("greet", style: .main, key: .return) {
                line.value = "hello, \(name.value)"
            }
        } status: {
            // verbatim: shown exactly as typed
            Text(line, verbatim: true)
        }
    }
}
```

The same program in the dark and the light theme:

<img src="docs/hello-dark.png" width="360" alt="A dark window titled hello, with a heading say hello, a text field labelled your name that holds the word world, a lime button labelled greet with the word return, and a status line that says hello, world."> <img src="docs/hello-light.png" width="360" alt="The same window in the light theme: a pale window with dark text, a dark green focus ring round the field that holds the word world, a dark green button labelled greet, and the status line hello, world.">

## Add it to your app

```swift
// in Package.swift
platforms: [.macOS("27.0")],
dependencies: [
    .package(url: "https://github.com/aryvector/mullion.git", from: "0.7.0")
],
```

Add `.product(name: "Mullion", package: "mullion")` to your target's dependencies. For a clone on your own Mac, write
`.package(path: "../mullion")` in place of the line with the address. [Starting](docs/starting.md) builds the
example above from an empty folder.

## Samples

[Ten small apps](Samples/README.md), each in its own style: a timer, a recipe book, a budget, a text console and more.

## Documentation

- **First steps:** [Starting](docs/starting.md), [Layout](docs/layout.md), [Values and undo](docs/values.md)
- **Building:** [Controls](docs/controls.md), [Lists, trees and tables](docs/collections.md),
  [Text, icons and pictures](docs/text-and-marks.md), [Commands and keys](docs/commands.md),
  [Windows and panels](docs/windows-and-workspaces.md)
- **Going further:** [Themes](docs/tokens-and-themes.md), [Drawing your own part](docs/custom-parts.md),
  [Accessibility](docs/accessibility.md), [Testing from a script](docs/test-driver.md),
  [Memory and speed](docs/resources.md)
- **Reference:** [the design](SPEC.md), [every control](CONTROLS.md)

## Status

This is version 0.7.0, and names may still change before 1.0. The [changelog](CHANGELOG.md) lists what changed and what
does not work yet. Mullion is made for Macs down to a MacBook Air with 8 GB, but has only been measured on a faster one.

## Licence

[MIT](LICENSE). The bundled font, JetBrains Mono, is under the [SIL Open Font License 1.1](fonts/OFL.txt).
