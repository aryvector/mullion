# The test driver

What you will have at the end: a debug build of your app driven from a shell, out of sight: clicks, keys, typed
text, scrolls and trackpad gestures sent to its window, a picture of the window written to a PNG file, and the
accessibility tree read as text.

Every Mullion app has the driver. It is compiled into debug builds only (the default of `swift build` and `swift
run`); a release build has none, and ignores the arguments below.

## A complete session

With the `hello` app of the README built (`swift build` in its folder):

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

The window opens out of sight, takes no focus and has no Dock icon, so the Mac stays free meanwhile. Each command
adds one line to the answers file (`tree` adds its lines first). The first tab puts the keyboard in the field,
`text` types "world" into it, return presses "greet", and the picture shows the status line "hello, world". The
commands wait in the pipe and are taken one after the other, so the `echo` lines may follow each other at once; but
the answers file is written later, so read it only once `quit` is answered, or wait for each answer as below.

The app wears the theme it would wear on a screen. To draw it in one theme, put a `settings.json` holding the
theme's name into the settings folder before the start: `{"format": 1, "theme": "dark"}`. The picture of the README
was made so, with the commands above.

### Waiting for each answer

A shell function that writes one command and waits until its answer is in the answers file:

```
send() {
    local before
    before=$(grep -cE '^(ok|error)' "$ANSWERS" 2>/dev/null || true)
    echo "$1" > "$PIPE"
    until [ "$(grep -cE '^(ok|error)' "$ANSWERS" 2>/dev/null || true)" -gt "${before:-0}" ]; do
        perl -e 'select(undef,undef,undef,0.1)'
    done
    tail -n 1 "$ANSWERS"
}

PIPE=/Users/you/scratch/hello.pipe ANSWERS=/Users/you/scratch/hello.answers
send 'wait'
send 'key tab'
```

It counts the lines that start with `ok` or `error`, which only answers do, and prints the last line once there is
one more. A line of `tree` never starts with either word.

## Starting a driven app

```
<app> --drive <pipe> --answers <file> [--settings <folder>] [--still]
```

- `--drive <pipe>`: a named pipe (made with `mkfifo`) from which the app reads commands, one per line.
- `--answers <file>`: a plain file to which the app adds one answer for each command: `ok`, or `error` and the
  reason.
- `--settings <folder>`: a scratch folder for the app's settings, which are the file `settings.json` in it. Without
  it a driven app keeps no settings and reads none, so a test never touches a person's own.
- `--still`: the window's clock stands, as for a hidden window, so that a picture is the same whenever it is taken.
  Without it, what waits for a pause or moves by itself does so as on a screen.

If what follows `--drive` is not a pipe, one of the two arguments is missing, or the answers file cannot be written
or is not a plain file, the app says so on its error output, writes nothing to the answers file, and ends with a
status that is not 0. Whoever drives starts an app of their own, with its own pipe, answers
file and settings folder.

## Commands and answers

- A command is one line. A carriage return before the line end is dropped. A line longer than 4,096 bytes, an empty
  line, and a line that holds a control character are each answered with an error.
- A command is answered when the app has handled every event it made; the next command is taken after that. `tree`
  writes its lines first and `ok` after them; `shot` and `stats` put their result after `ok` on the same line.
- A command written wrongly is answered `error wrong values. Write it as: ` and the command's form; an unknown word
  `error unknown command: ` and the word; a key the driver cannot press `error that key is not known: ` and the
  key. Any other error says in plain words what stood in the way: no window of that title, a place outside the
  window's content, a shot path that does not end in `.png`, a number above 100,000. A shot that cannot be written
  names its whole path; any other word of a refused line is shown by its first 32 characters.
- A menu of the system's own waits until a person closes it, so a driven app closes it at once: a right click, a
  click with `⌃` or `key ⌃return` in a text that is typed in is answered with an error that says so. The menu can lie
  on the screen for an instant. The right-click menus of Mullion are its own; they open, and stand in `tree`.
  The system's list of words, which F5 opens in a text that is typed in, does not open in a driven window.
- After an error the app goes on. `quit` is the last line answered.
- The app keeps the pipe open itself: a writer may send one command per shell call, or keep the pipe open and write
  a line after each answer. At most 256 commands wait; a writer that sends more is held until there is room.
- A number is written with digits, a minus before them at most, and at most one point with digits on both sides.

**Where.** Points are counted from the top left corner of the window, title bar included, in a right-to-left window
too: the driver counts as the screen and `shot`'s columns (divided by 2) do, not in reading order. Mullion draws the
title bar itself, inside the window's content, so the content starts at the top edge. The bundled themes make the
title bar `size.bar`, 30 points, tall, so the first part under it starts at about 30 plus the padding. `tree`,
clicks, drags, moves and `shot` all count the same way: the box `tree` gives for a part is the place to click it.
In a right-to-left window a part at the leading edge has a large `x`, near the window's width. A click or the start of a drag lies on the window, from 0 up to but not at its width and height; a drag may end
beyond it. What stands in the title bar takes clicks as anywhere else: the workspace tabs, the layout button and
the parts of `bar:`. A press on the free room of the title bar is counted as a pull on the window (`window-drags`
in `stats`), and the window stays where it is.

| Command | What it does |
|---|---|
| `[double] click <x> <y> [right] [keys]` | A click, or a right-click, with held keys such as `⌘⇧`. `double` before `click` makes it a double-click. |
| `move <x> <y>` | The pointer moves there with no button down, so what lies there shows that the pointer is over it. |
| `key <keys>` | A key press: held keys by their signs (`⌘ ⇧ ⌥ ⌃`), then one key. A key is its character, or its name: `space`, `return` (`↩`), `enter` (`⌤`, the number pad's), `tab` (`⇥`), `escape` or `esc` (`⎋`), `delete` (`⌫`), `⌦`, `← → ↑ ↓`, `home`, `end`, `pageup`, `pagedown`, `f1` to `f12`. Examples: `key ⌘K`, `key ⇧←`, `key space`. |
| `drag <x1> <y1> <x2> <y2> [keys]` | Press, move in steps, let go. |
| `scroll <dx> <dy> [keys]` | A scroll that begins, moves and ends, where the driver's pointer is: at the last click or the end of the last drag, and in the middle of the content before either. |
| `gesture magnify <amount> <x> <y>` | A pinch that begins, changes by the amount and ends, at that place. |
| `gesture smart <x> <y>` | A two-finger double tap at that place. |
| `gesture swipe <left, right, up or down>` | A swipe, where the driver's pointer is, and on the title bar before the pointer was moved. |
| `text "<characters>"` | Typing into the part with the focus, handed over as composed text. The quotes are needed and are not typed. A field that gets the focus has its whole text selected, so `text` then replaces it; to empty a field, give it the focus and send `key delete`, or `key ⌘A` first while it has the focus already. |
| `shot <path>` | The window drawn offscreen to a PNG file at that path, which ends in `.png` and may stand in quotes: in sRGB, at scale 2, the title bar too. A path that does not start with `/` counts from the folder the app was started in; the folder must exist, or the answer is an error. The answer gives the size in pixels: `ok 720x364`. The system's three window buttons are not in it; the three buttons of a drawn frame are. A hosted view is drawn in at its box from its own layer, under what Mullion draws over it; a view that draws with the graphics card was not tried and may come out empty. |
| `tree` | The accessibility tree as text (below). |
| `wait` | Draws what has changed, and answers once every value change has been drawn and every picture that was being read is shown or has failed. |
| `stats` | The counters of the build on one line, as `name=value` pairs: frames and layers drawn, layouts and parts measured and placed, events by kind, the window's size and place, memory footprint, processor time, and, as the last pair, the theme worn. |
| `size <width> <height>` | Resizes the window's content to that size in points. The window keeps its smallest size and stays inside its screen; read the size it took from `stats`. |
| `window <title>` | Chooses the window that the next commands go to; at start it is the first window. The title may stand in quotes. |
| `quit` | Ends the app, as its Quit command does. |

The gestures enter at Mullion's own input layer, one step below the system's event, which a program cannot make up.
`scroll` and `move` are handed to the window directly, since the system sends them only to the window under the
real pointer. A key press with ⌘ is offered to the window before the menus, since a driven window is never the
front one. Everything else takes the same path as real input. The real pointer is never moved, and no system
permission is needed.

`text` hands over composed text; what an input method does while a text is being composed is not driven.

## The tree

One element a line, indented two spaces for each step of depth: its role (and `/` its subrole, where it has one),
its name in quotes, `value="…"`, its states, and its box as `at <x>,<y> <width>x<height>` in points from the top
left corner of the window, title bar included. The states are `focused`, `selected`, `default` (the button that
return presses), `off`, and, for a group or a menu button of Mullion's, `expanded` or `collapsed`. A heading's
value is its level. A value said in words is written as it is said: `60%` for a slider at 0.6, `working` for a bar
whose end is not known. Inside the quotes a backslash, a quote, a line end and a carriage return are written `\\`,
`\"`, `\n` and `\r`. What a scroll cuts off is not in the tree until it is scrolled into view.

The tree of the `hello` app after the session above, but for the three window buttons of the system:

```
AXWindow/AXStandardWindow "hello" at 0,0 360x182
  AXGroup "hello" at 0,0 360x182
    AXHeading "say hello" value="1" at 12,42 87x17
    AXTextField "your name" value="world" focused at 18,91 324x14
    AXButton "greet" value="return" default at 12,118 72x28
    AXStaticText "hello, world" value="" at 8,162 80x16
ok
```

- A text's words are its name, and its value is empty. A field's words are its value.
- A text field's box changes with the focus. Without it, the box is the field with its label (`at 12,67 336x43`
  before the tab); with it, the box is the line being typed in (`at 18,91 324x14`). Both lie in the field.
- A text that holds nothing has no line, as the status line's `Hint()` with nothing to say; it gets one as soon as
  it shows a text.
- The items a custom part names in `reader(in:_:)` stand at the same depth as the part, not under it.

The tree is the window only. The menu bar is not in it, and no command of the driver opens or reads a menu of the
menu bar: to check that a command is there, use command search (⇧⌘P) and read its rows with `tree`.

The tree is read from the same objects a screen reader is given, so a test of what a screen reader hears reads it.

## In a test of your own

A Swift test can start the built app with `Process`, make the pipe with `mkfifo`, write lines to it, and read the
answers file after each line until its answer is there. Mullion's own tests do this; nothing of it is public API.
