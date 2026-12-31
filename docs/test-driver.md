# The test driver

Run your app from a shell, out of sight: send it clicks, keys, text and gestures, save a picture of its window, and read what a
screen reader would find. Every Mullion app has the driver in its debug builds, the default of `swift build` and `swift run`. A
release build has none and ignores its arguments.

## A session

Build the `hello` app of the README with `swift build` in its folder. Then:

```
mkdir -p /Users/you/scratch/hello-settings
mkfifo /Users/you/scratch/hello.pipe
.build/debug/hello --drive /Users/you/scratch/hello.pipe --answers /Users/you/scratch/hello.answers \
    --settings /Users/you/scratch/hello-settings --still &

echo 'wait' > /Users/you/scratch/hello.pipe
echo 'tree' > /Users/you/scratch/hello.pipe
echo 'key tab' > /Users/you/scratch/hello.pipe
echo 'text "world"' > /Users/you/scratch/hello.pipe
echo 'key return' > /Users/you/scratch/hello.pipe
echo 'shot /Users/you/scratch/hello.png' > /Users/you/scratch/hello.pipe
echo 'quit' > /Users/you/scratch/hello.pipe

cat /Users/you/scratch/hello.answers
```

Tab puts the keyboard in the field, `text` types "world" into it, and return presses "greet". In the picture the status line says
"hello, world". The window takes no focus and has no Dock icon, so you can go on using the Mac.

Commands wait in the pipe, so the `echo` lines may follow each other at once. The answers are written later: read the file once
`quit` is answered, or wait for each answer.

### Waiting for each answer

This shell function writes one command and waits for its answer:

```
send() {
    local before after
    before=$(grep -cE '^(ok|error)' "$ANSWERS" 2>/dev/null || true)
    echo "$1" > "$PIPE"
    after=
    until [ "${after:-0}" -gt "${before:-0}" ]; do
        perl -e 'select(undef,undef,undef,0.1)'
        after=$(grep -cE '^(ok|error)' "$ANSWERS" 2>/dev/null || true)
    done
    tail -n 1 "$ANSWERS"
}

PIPE=/Users/you/scratch/hello.pipe ANSWERS=/Users/you/scratch/hello.answers
send 'wait'
send 'key tab'
```

It counts the lines that start with `ok` or `error`, which only answers do, and prints the last one once there is one more.

### Choosing the theme

The app wears the theme it would wear on a screen. To choose another, put a `settings.json` into the settings folder before the
start: `{"format": 1, "theme": "dark"}`.

## Starting a driven app

```
<app> --drive <pipe> --answers <file> [--settings <folder>] [--still] [--text-scale <number>]
```

- `--drive <pipe>`: a named pipe, made with `mkfifo`. The app reads commands from it, one per line.
- `--answers <file>`: a plain file. The app adds one answer for each command: `ok`, or `error` and the reason.
- `--settings <folder>`: a scratch folder for the app's `settings.json`. Without it a driven app reads and keeps no settings, so
  a test never touches a person's own.
- `--still`: stops the window's clock, so that a picture is the same whenever it is taken. Otherwise, what waits for a pause or
  moves by itself does so. With it a `SearchField` writes what is typed only on return: send `key return` after `text`. Command
  search lists what fits at once, and return there runs the line that is lit.
- `--text-scale <number>`: the text size that is 100%, in place of the app's own `textScale`. With 1 a picture can be compared
  with a design that was drawn at the size of the tokens.

Give each app you drive its own pipe, answers file and settings folder.

The app ends at once if what follows `--drive` is not a pipe, if one of the first two arguments is missing, or if the answers file
cannot be written or is not a plain file. It says so on its error output, leaves the answers file alone, and ends with a status
that is not 0.

## Commands

| Command | What it does |
|---|---|
| `[double] click <x> <y> [right] [keys]` | A click, or a right-click, with held keys such as `⌘⇧`. `double` before `click` makes it a double-click. |
| `move <x> <y>` | Moves the pointer there with no button down, so what lies there shows that the pointer is over it. |
| `drag <x1> <y1> <x2> <y2> [keys]` | Press, move in steps, let go. |
| `scroll <dx> <dy> [keys]` | A scroll that begins, moves and ends, where the driver's pointer is. That is the last click or the end of the last drag, and the middle of the content before either. |
| `key <keys>` | A key press, such as `key ⌘K`, `key ⇧←` or `key space` ([below](#keys-and-text)). |
| `text "<characters>"` | Types into the part with the focus. The quotes are needed and are not typed. |
| `gesture magnify <amount> <x> <y>` | A pinch at that place that begins, changes by the amount and ends. |
| `gesture smart <x> <y>` | A two-finger double tap at that place. |
| `gesture swipe <left, right, up or down>` | A swipe where the driver's pointer is, and on the title bar before the pointer was moved. |
| `files <x> <y> "<path>" ["<path>" ...]` | Files dragged in from another app, as the Finder, and let go at that place. An error where nothing takes them. |
| `shot <path>` | Draws the window to a PNG file ([below](#pictures)). |
| `stale` | Compares the screen with the window drawn anew ([below](#what-was-left-on-the-screen)). |
| `tree` | Writes the accessibility tree as text ([below](#the-tree)). |
| `wait` | Draws what has changed. Answers once every value change has been drawn and every picture that was being read is shown or has failed. |
| `stats` | The counters of the build on one line, as `name=value` pairs: frames and layers drawn, layouts, parts measured and placed, events by kind, the window's size and place, memory footprint, processor time and, as the last pair, the theme worn. |
| `size <width> <height>` | Resizes the window's content to that size in points. The window keeps its smallest size and stays inside its screen; read the size it took from `stats`. |
| `window <title>` | Chooses the window that the next commands go to; at start it is the first window. The title may stand in quotes. |
| `quit` | Ends the app, as its Quit command does. It is the last line answered. |

The driver never moves the real pointer and needs no system permission. Its commands take the same path as real input, with
three exceptions:

- Gestures and `files` enter at Mullion's own input layer, one step below the system's event, which a program cannot make up.
- `scroll` and `move` are handed to the window directly, since the system sends them only to the window under the real pointer.
- A key press with ⌘ or ⌃, an arrow or a function key is offered to the window before the menus, since a driven window is never
  the front one. An `NSEvent` monitor of the app's own does not see such a press; test what it does with an event that is given to
  `NSApplication.sendEvent`.

A driven app leaves your clipboard alone: ⌘X, ⌘C and ⌘V in a text that is being typed in are answered with an error. So is
`quit` while a dialog is open.

### Where a point is

Points are counted from the top left corner of the window, title bar included. Click a part where `tree` gives its box, or divide
a pixel of `shot` by 2.

- In the bundled themes the title bar, `size.bar`, is 30 points tall. The first part under it starts at about 30 plus the padding.
- A `drag` is one whole gesture: nothing can be asked, pressed or pictured in the middle of it.
- A `click` and a `key` go down and come up at once, so a button or a command that acts [while it is held](controls.md#button) gets
  both, and what shows in between cannot be pictured.
- `scroll` with a minus in `dy` goes down. `window` needs the title's own capitals.
- A right-to-left window is counted from the left too, so a part at its leading edge has an `x` near the window's width.
- A click or the start of a drag lies on the window, from 0 up to but not at its width and height. A drag may end beyond it.
- What stands in the title bar takes clicks: the workspace tabs, the layout button and the parts of `bar:`. A press on its free
  room counts as a pull on the window (`window-drags` in `stats`), but the window stays where it is.

### Keys and text

`key` takes the held keys by their signs (`⌘ ⇧ ⌥ ⌃`), then one key. A key is its character, or one of these names: `space`,
`return` (`↩`), `enter` (`⌤`, the number pad's), `tab` (`⇥`), `escape` or `esc` (`⎋`), `delete` (`⌫`), `⌦`, `← → ↑ ↓`, `home`,
`end`, `pageup`, `pagedown`, `f1` to `f12`.

A field that gets the focus has its whole text selected, so `text` replaces it. To empty a field, give it the focus and send
`key delete`. If it has the focus already, send `key ⌘A` first.

`text` hands over composed text. What an input method does while a text is being composed is not driven.

### Pictures

`shot` gives the window as it is on the screen, title bar too, in sRGB at scale 2. The answer gives the size in pixels: `ok 720x364`.

- The path ends in `.png` and may stand in quotes. One that does not start with `/` counts from the folder the app was started
  in. The folder must exist, or the answer is an error.
- The system's three window buttons are not in the picture. The three buttons of a drawn frame are.
- A hosted view is drawn in at its box from its own layer, under what Mullion draws over it. A view that draws with the graphics
  card was not tried and may come out empty.

### What was left on the screen

Mullion draws only what changed. A part that changes and does not say so, or a custom part that draws from something no `Value`
holds, leaves its old picture on the screen. `stale` draws the window anew beside the screen and compares the two:

```
stale 312,96 220x40 "Your brand"
without the text typed in 40,120 200x22
ok
```

- A line `stale` for each box that differs, with the name of what stands there now. The names may be empty.
- A line `without` for each box that is not compared: a text that is typed in and a hosted view, whose pixels are the
  system's, and a progress bar that has not drawn its last change yet, as it draws a few times a second at most.
- A slanted line over several of the window's layers, or drawn again in part, is not told: the system rounds its edge a
  little differently then.
- `ok` alone says that the screen is right. Mullion's own tests ask after each step.

It looks at the window chosen with `window`, with what lies over it, such as a menu. It draws what waits to be drawn before it
looks, so no `wait` is needed; a value that changes later needs one.

### System menus

Mullion's own right-click menus open, and stand in `tree`. A menu of the system's own would wait for a person, so a driven app
closes it at once and answers with an error that says so. It opens in a text that is typed in, for a right click, a click with
`⌃` or `key ⌃return`, and can lie on the screen for an instant. The system's list of words, which F5 opens in such a text, does
not open in a driven window.

## Answers and errors

The app answers a command when it has handled every event the command made, then takes the next. `tree` and `stale` write
their lines before `ok`; `shot` and `stats` put their result after `ok` on the same line.

| Answer | Why |
|---|---|
| `error wrong values. Write it as: ` and the command's form | The command was written wrongly. |
| `error unknown command: ` and the word | There is no such command. |
| `error that key is not known: ` and the key | The driver cannot press that key. |

Any other error says in plain words what stood in the way: no window of that title, a place outside the window's content, a shot
path that does not end in `.png`, a number above 100,000. A shot that cannot be written names its whole path. Any other word of a
refused line is shown by its first 32 characters. After an error the app goes on.

- A command is one line of at most 4,096 bytes. An empty line, or one that holds a control character, is an error. A carriage
  return before the line end is dropped.
- A number is digits, with at most a minus before them and one point that has digits on both sides.
- The app keeps the pipe open, so you may send one command per shell call, or keep it open too and write a line after each answer.
- At most 256 commands wait. A writer that sends more is held until there is room.

## The tree

This is the `hello` app after the session above, without the system's three window buttons:

```
AXWindow/AXStandardWindow "hello" at 0,0 360x182
  AXGroup "hello" at 0,0 360x182
    AXHeading "say hello" value="1" at 12,42 87x17
    AXTextField "your name" value="world" focused at 18,90 324x16
    AXButton "greet" value="return" default at 12,118 103x28
    AXStaticText "hello, world" value="" at 8,162 80x16
ok
```

Each element is one line, indented two spaces for each step of depth. It holds, in this order:

1. its role, and `/` its subrole where it has one
2. its name in quotes
3. `value="…"`
4. `described="…"` where a screen reader says another word than the role's own, such as "column heading" for the head of a column
5. its states: `focused`, `selected`, `default` (the button that return presses), `off`, and `expanded` or `collapsed` for a
   group or a menu button of Mullion's
6. its box as `at <x>,<y> <width>x<height>`, in points from the top left corner of the window

How to read a line:

- A text's words are its name, and its value is empty. A field's words are its value. A heading's value is its level.
- A value said in words is written as it is said: `60%` for a slider at 0.6, `working` for a bar whose end is not known.
- A row of a list, table or tree is one line, with all its texts as its name: `AXRow "Rice, 800 g"`. Its texts have no lines of
  their own.
- Inside the quotes a backslash, a quote, a line end and a carriage return are written `\\`, `\"`, `\n` and `\r`.
- A text field's box changes with the focus. Without it, the box is the field with its label (`at 12,67 336x43` before the tab).
  With it, the box is the line being typed in (`at 18,90 324x16`). Both lie in the field.
- The items a custom part names in `reader(in:_:)` stand at the same depth as the part.

What is not in the tree:

- What a scroll cuts off, until it is scrolled into view.
- A text that holds nothing, such as the status line's `Hint()` with nothing to say. It gets a line as soon as it shows a text.
- The menu bar. No command opens or reads its menus. To check that a command is there, open command search (⇧⌘P) and read its
  rows with `tree`.

A screen reader is given the same objects, so use the tree to test what it hears.

## In a test of your own

A Swift test can start the built app with `Process`, make the pipe with `mkfifo` and write lines to it. After each line, read the
answers file until the answer is there. Mullion's own tests do this, with helpers that are not public API.
