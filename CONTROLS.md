# Mullion: the controls

Every ready-made part, by group. Read `SPEC.md` first: it explains values, commands and tokens.

**How to read an entry**

| Line | Meaning |
|---|---|
| **Use it for** | When this is the right control, and when another one is. |
| **Properties** | What the app can set. A property marked *value* takes a value (`SPEC.md` section 6) and follows it. |
| **States** | Every look the control can have. Each one is in the pictures and in the demo app. |
| **Keys** | What the keyboard does when the control has focus. Tab and shift-tab always move on and back. |
| **Pointer** | What a click, a drag or the scroll wheel does. |
| **Spoken** | What a screen reader says: role, name, value. |
| **Cost** | What its resource test measures. The numbers are in `SPEC.md` section 15. |

**True of every control**, so not repeated below:

- It can be turned off with `when:` (a value). Off is drawn in `color.off`, takes no input, is skipped by tab, and
  is still read by the screen reader, as "dimmed".
- It has a tooltip if it has a hint: name, key, one line. The tooltip shows after a short rest of the pointer and
  on keyboard focus.
- Its click area is at least `size.target` on each side.
- Its focus ring is `line.focus` in `color.focus`, outside its edge.
- Its look comes only from tokens. No state is shown by colour alone.
- Its corners are rounded by `radius`, which is 0 in the bundled themes: those of controls, messages, menus, tooltips and
  dialogs, and of the focus ring round them. The ends of a control are half circles at the most. A box smaller than
  `size.control`, such as a tick box, is rounded by a quarter of its side at the most, so that it stays a box. Panels, tabs,
  rows and the window's own buttons stay square.
- With "reduce motion" on, it changes state at once.
- **Mixed.** A control that shows a value (text field, number field, slider, select, colour field, choice, switch,
  tick box) can be told that the things it edits differ. It then shows the word "mixed" in `color.muted` (a tick
  box shows its dash), is spoken as "mixed", and the first change sets the value for all of them.

## Contents

| Group | Parts |
|---|---|
| [Text and marks](#text-and-marks) | text, heading, key chip, icon, picture, rule |
| [Buttons](#buttons) | button, main button, toggle button, tool strip, link |
| [Selecting](#selecting) | tick box, choice, switch, select, menu |
| [Entering](#entering) | text field, text area, number field, search field, key field, colour field |
| [Ranges](#ranges) | slider, progress, meter |
| [Collections](#collections) | list, tree, table |
| [Window parts](#window-parts) | title bar, panel, tabs, split, scroll, status line, layout menu, workspace tabs |
| [Messages](#messages) | hint, inline message, empty state, tooltip, dialog |
| [Ready-made tools](#ready-made-tools) | command search, shortcuts editor, theme picker |

**As built on the Mac.** Every part of the table above, with tooltips and the three buttons of the drawn
window frame ("Title bar", below). What a user must know:

- A selectable text is selected as a whole; a part of it cannot be selected.
- A table moves its rows by drag or by "move up" and "move down" only while it is not sorted; a tree moves a row
  among the rows beside it.
- A list, a tree or a table does not scroll by itself while a row is dragged to its edge. "Move up" and "move
  down" move the selected rows one place at a time, also past the edge of the view.
- A scroll moves the strips already drawn and draws a strip when it comes into view (`SPEC.md` section 15, "A
  scroll moves what is drawn"). Under a menu, a dialog or a tooltip, inside another scrolled area, and around a
  list, a tree, a table or a hosted view, the area is drawn whole at each scroll.
- A tooltip that reaches over a text area, or over the field being typed in, shows behind it.

**How the entries are read**, where a line could be read two ways:

- **Tool strip across.** A strip that runs across keeps the length it has with names shown, also while they are
  hidden, so that "hide names", its last item, stays in its spot.
- **Spoken places and counts.** A place ("2 of 3"), a count ("5 items") or a state in words ("on") that an entry
  speaks is part of the value the control gives the screen reader, as a list's rows do; `tree` shows it in
  `value`.

**Where a test holds something no line says:**

- **Theme picker.** "Every theme found" lists each theme once. A theme's twin of more contrast is no row of
  its own: the "more contrast" switch is the one control for it, and reads "on" while a twin is worn.
- **Focus ring at an edge.** "Outside its edge" holds where there is room outside. A part that lies at the
  window's edge or wall to wall with the next part, as a panel's title bar does, has its ring just inside its
  edge, where nothing cuts it. So has a part at the edge of a scrolled area. A split line and a tick box
  have no room inside: their ring stands outside, and is cut where the window ends.
- **Focus ring on the accent.** A ring that stands inside a part filled with `color.solid`, as the chosen tool, the
  current workspace and the front one of the boxed tabs in a panel, is in `color.on-solid`, with a rim of the fill round it.
- **Panel menu.** "A menu with move, float, hide and help": float and hide are offered where a layout menu can
  bring the panel back. A workspace that stands inside another part of its window has no layout button: the
  menu of its panels offers "move to", and the app's help where it gave one.
- **Tool strip down.** With its names hidden, a strip that runs down is as wide as its pictures. "Show names"
  stands at the corner where "hide names" began.
- **Menu.** A submenu with no line of its own is no line of its menu. The status line says the hint of the row under the
  pointer, or why that row is off; after a key it speaks of the lit row. No tooltip lies over a menu.
- **Key chip.** The tooltip of a key chip made from a command says the command's name, its key and its hint.
- **Settings file.** A value that cannot be read is left out and named, and the rest of the file is used. A
  name written twice still makes the whole file a broken one.

**Where the text leaves a thing open:**

- **Empty collection.** The app gives the empty state's lines and its button with `empty:`. Without them the
  library shows the outline and "nothing here yet".
- **Scroll bar.** The thumb is what is grabbed: it is `size.target` wide, and as long at the least. A press on
  the track beside it goes to what lies under it, so the last row and the last column can still be pressed.
- **Folded panel.** A folded panel adds "folded" after its count where its bar has room. After a note it adds nothing: the
  note says what is in it, and the arrow that it is folded. Outside a workspace, as in a form, no line is drawn under it.
- **Layout menu.** While the arrangement on screen is a kept one, "save this arrangement" reads "remove" and
  its name, and removes it. It is the one way to remove a kept arrangement. For another name, remove it and save it again: the
  key that was given to it goes with the old name.
- **Workspace tabs** take left and right while they have the keyboard, as Tabs do.
- **A key nothing took.** An arrow, page or home key that no part and no command took scrolls the window's
  first scrolled area, so a text in which nothing takes the keyboard is still read to its end.
- **Typing jumps in a long collection.** A press looks for the row for 2 ms and no longer. Where that is not
  enough the look goes on in pieces of 2 ms, with a rest of 2.5 ms between two of them, and the jump follows
  when the row is found. With 100,000 rows the row is on screen 10 to 23 ms after the first letter since the
  rows changed (measured, optimised build), and at once for each letter after it. As built: the pieces and rests stay as written. The look asks the app for the texts of many rows in one call,
  and takes the first eight letters of a text at once. The 10 to 23 ms are read with sixteen jumps back to back;
  in a debug build they are 38 to 110 ms.
- **Tool strip.** It takes the kit's own axis, across or down, last and without a label.
- **A tooltip of a part as tall as the window** stands beside the part, on the side with more room.
- **Reset this key** gives a key the command had taken back to the command that had it, where that one has room
  for it: a command has two keys at the most.
- **A dialog and the keyboard.** When a dialog closes, the keyboard goes back to the part that had it. Where
  that part left the window meanwhile, the dialog stays open until it is answered.

**Collections**, where a line could be read two ways:

- **A collection has no outline.** The page or the panel round it is its edge. Its focus ring goes round the
  rows; in a table, round the rows or round one heading. While a selected row shows, it is filled and says where the
  keyboard is: there is no ring round the rows then, except with "more contrast".
- **`selected` of a list and of a table holds places** in the app's list, counted from 0, and follows its things
  when rows are put in or taken out, and whatever the table is sorted by. **Of a tree it holds things**, as
  `open` does: a place in a tree changes with every fold. A thing stands in a tree once.
- **Tree.** The app says of a row whether it `holds` others, and gives its `children` when it is unfolded. A
  row that is folded away is no longer selected. A click on the arrow folds; a click on the row selects.
- **Table, sorting.** The table shows the rows in the order of the heading that was clicked and leaves the
  app's list as it is. A column says how two rows compare (`sorts`); a column without it does not sort. Rows
  that are equal keep the list's order.
- **Table, columns.** A width is fixed or shares the room that is left, and is never under its smallest. The
  order, the widths the user gave and what is hidden live as long as the table does. The last column that
  shows cannot be hidden.
- **Table, the heading row by keyboard.** It is one stop of the tab key. Left and right go from heading to
  heading; space or return sorts; option with an arrow sizes the column, option and shift with an arrow moves
  it; the down arrow opens the list of the columns. Escape while a heading is dragged puts the columns back.
- **Table, editing.** A column says how its cell is edited (`edit`). Then the keyboard is on one cell of the
  row, with an outline; left and right move it. Leaving the table, a press elsewhere in it and a scroll take
  what was typed, and so does the row leaving the view, as in a window that is made small; escape does not. Tab
  goes to the next cell that can be edited, also in the next row. Return or a double click on
  a cell that cannot be edited opens the row.
- **Typing jumps** after a pause starts a new word, as in a menu.

**Buttons, selecting, entering and ranges**, where a line could be read two ways:

- **Held.** A button that is held shows its name a thin line lower; a knob that is held is wider. The pointer over
  a control changes a colour and nothing else.
- **Mixed** is the word "mixed", drawn where the value would be: after a choice's row or under its list, beside
  a slider, in a number field and a colour field. A tick box shows its dash, a switch its knob in the middle.
  A mixed text field sets its things when the typing is done.
- **Switch.** The knob follows a drag; let go past the middle and it changes. Escape calls the drag off.
- **Slider.** A click on its number lets the user type it, as it is shown, with its sign or without ("40%",
  "40"), and up and down step it there, by ten steps with shift; a double click on the line puts back
  `default`. A mark is a short line under the track, two points wide.
- **A selectable text** is as tall as `size.target`.
- **Key field.** `check` is the app's: it says why a key cannot be the shortcut and what to do. A refused key
  is not taken, the reason shows under the field, and the field goes on recording.
- **Colour field.** `tokens` are the theme's colours its menu offers: every colour of the kit, or the app's
  own. A typed colour may be short hex (`#cf0`). The windows of an app share one colour picker.
- **Escape** in a text field or a text area puts back the text of the focus also after a return took another
  one, in the field and in the value; a second escape is the window's. A field of things that differed, and
  a number field, go back to what stood before the typing. Undo after a text was put back brings nothing of the
  typing back: the field has no step of its own then, so ⌘Z takes back the window's last step, if there is one, as in
  a field where nothing was typed (`SPEC.md` section 6).
  The text escape puts back is checked as it stands. Typing that is taken back, by undo or by deleting, is no
  change: leaving the field then sets nothing. As built: where the value was set from elsewhere while the field
  has the keyboard, as by a command or undo, the field shows it, what is typed after is a change of that value, and
  escape goes back to it. What the app makes of a typed text, such as capitals, is the field's own change and none
  from elsewhere: escape goes back past it. Escape puts back also the values a return changed that the app keeps out
  of undo.
- **A problem** under a field goes when the field is left and shows a value that is right again. A text field's value
  takes a wrong text too, so its problem stays until the text is right. A press beside every control lets the focus go. A press on a
  button or a toggle button leaves it where it is, and takes what was typed there first.
- **Units in words.** A number field (`unitSpoken`) and a meter (`speaks`) give a screen reader the unit as it
  is said: "30 points", "minus 6 decibels".
- **Progress.** `failed` is the message that takes a failed bar's place. It is drawn as an inline message of
  the kind "problem": the outline, the mark, the word in bold, then the text as one paragraph; spoken
  "problem: …". The escape sign of a running button shows only while escape would stop it.
- **The focus ring and a menu.** A menu that lies over its own part, as a select's does, hides the part's ring.
  A menu beside its part, as a colour field's, lies over a piece of the ring; the rest of the ring stays.
- **Gaps and padding** are steps of the space scale; another number stops a debug build.
- **Icons.** Zoom is two corners that point apart, record a ring with a small ring in it, hide an eye with a
  pupil under a slash. Slip is an arrow both ways inside a box, slide one that leaves it, rate stretch one between two lines.

## Text and marks

<details>
<summary><b>Text</b></summary>

- **Use it for** any words the user reads but does not change.
- **Properties:** the text (fixed or a *value*); `rank`: `.ink`, `.muted`, `.accent`, `.warning`, `.problem`; `bold`; `size`: a `text`
  token;
  `face`: `.mono` or `.prose`; `lines`: one line cut with "…", or wrap; `cut`: at the end or in the middle;
  `verbatim`: shown as given, never looked up in the text table and never re-cased (`SPEC.md` section 10).
- **States:** shown, cut (the full text is in the tooltip). A text that follows a value and keeps its width
  is drawn again alone; one whose width changes has the window laid out again.
- **Pointer:** text can be selected and copied when `selectable` is on. Off by default. A press selects the
  whole text; so does the tab key, which stops at such a text. Copy takes it as written. Escape lets go of it.
- **Pressed** (`onPress`), it is a control that looks as the text does: a line under it while the pointer is over it, a thicker
  one while it is held. Space and return press it. Empty, it is no stop. Spoken as a button.
- **Spoken:** the text as written, not as shown (`SPEC.md` section 10).
- **Cost:** memory per text, layout time for 1,000 texts, redraw when its value changes.
</details>

<details>
<summary><b>Heading</b></summary>

- **Use it for** the title of a section inside a window or panel.
- **Properties:** the text; `level`: 1 or 2; `prefix`: off for the title of a box, such as a form, which is then bold in
  `text.body`, as a panel's title is.
- **Look:** bold, `text.title`, with `text.heading.prefix` in `color.accent` in front. The prefix is decoration: it
  is not spoken and not copied.
- **Spoken:** "heading, level 1, say hello". Screen reader users can jump between headings.
</details>

<details>
<summary><b>Key chip</b></summary>

- **Use it for** showing a shortcut next to a name. Buttons, menus and tooltips place it by themselves.
- **Properties:** a key, or a command id (then it follows the user's own shortcut for that command).
- **Look:** `text.small`, `color.muted`, in the system's own notation for keys (on the Mac: ⌘, ⌥, ⇧, ⌃).
- **Spoken:** the key in words: "command S".
</details>

<details>
<summary><b>Icon</b></summary>

- **Use it for** a small picture beside a name. Never as the only way to tell what a control does, unless the user
  chose to hide names. Icons sit with names; names show by default.
- **Properties:** the icon's name from Mullion's set, or an app's own icon drawn the same way with the painter;
  `rank` as for text.
- **Look:** `size.icon`, one stroke of `line.icon`, square line ends, no fill. One set, one weight.
- **How the set is made:** stroke paths written in Swift on a 14-point grid. No SF Symbols, no picture files, no
  SVG reading.
- **The set:** fold arrow (open and closed), tick, dash, close, minimise, zoom, search, clear, more, add, remove, layout, note mark,
  warning mark, problem mark, play, step back, step forward, stop, record, lock, hide, mute, folder, file, loop; for the tools of an editor select, split,
  roll, slip, slide, ripple, rate stretch, zoom in, trim start and trim end. An app that needs more draws them with the painter in
  the same way.
- **Spoken:** nothing when it sits beside its name. A name of its own when it stands alone.
</details>

<details>
<summary><b>Picture</b></summary>

- **Use it for** a photo, a thumbnail or a frame.
- **Properties:** the source (a file or pixels the app gives); `fit`: fill the box, fit inside it, stretch to
  it, or true size;
  `name`, for the screen reader.
- **States:** loading (a `color.track` box of the final size, so nothing jumps), shown, failed (the name and a mark).
- **Spoken:** "image", and its name. A picture without a name is skipped as decoration.
- **A file is hostile input:** which kinds are read and the limits are in `SPEC.md` section 15.
- **Cost:** decoded off the main thread at the shown size; memory per picture; the cache limit holds.
</details>

<details>
<summary><b>Rule</b></summary>

- A one-line divider, `line.thin` in `color.line`, across or down. Not spoken.
</details>

## Buttons

<img src="Tests/MullionTests/Pictures/buttons-dark.png" width="720" alt="A page of buttons in the dark theme. Buttons: duplicate, add with a plus, save as preset with its key ⌘S, a bare close button with a cross, and paste turned off. The main button export with its key ⌘E beside an empty progress bar at 0%; publish turned off beside a stop button and a bar that is working. A toggle button snap off, loop on with a tick, mute turned off, and two links, show in folder and open the log, the second turned off.">
<img src="Tests/MullionTests/Pictures/buttons-light.png" width="720" alt="The same buttons in the light theme.">

<details>
<summary><b>Button</b></summary>

- **Use it for** an action. For on and off use a toggle button, a tick box or a switch.
- **Properties:** a name and a block; or a command id, which gives the name, key, hint and on/off state;
  `style`: `.plain`, `.main`, `.bare` (no outline, for a title bar or a tool strip); `icon`; `key`.
- **As a line of a list,** bare and as wide as it is given, it shows its key at its end, as a menu does.
- **In a narrow row** a button keeps its width, unless it is given a shorter word with `short`: it then leaves out its key
  first, and shows the word when that is not enough. Its name and its key are still spoken, and stand in the tooltip.
- **States:** rest, pointer over, pressed, focus, off, running (see main button).
- **Keys:** space or return presses it. Its own key presses it from anywhere in the window. The key is shown after the name
  in the system's signs, the space key as "space"; escape and return alone are shown as "esc" and "return".
- **Pointer:** it acts when the button is let go inside it. Moving out before letting go cancels. The keyboard stays where it
  was in the same panel, so that space after a press is not the button's. With the keyboard in another panel or in none, the
  press takes it, and the keys of the button's panel work. A button that opens a menu takes the keyboard too, and so does one
  that can be stopped with escape.
- **Held:** with `whileHeld` it acts for as long as it is held, as one that shows a picture without its effects: from the button
  going down until it comes up or the pointer leaves it, and while space, return or its own key is down. Escape ends it. A
  screen reader's press has no end: it runs the action.
- **Spoken:** "duplicate, button". With a key: "save as preset, button, command S".
- **Cost:** memory per button; redraw on state change.
</details>

<details>
<summary><b>Main button</b></summary>

- **Use it for** the one action a window is for: export, save, greet. One per window or dialog at most.
- **Look:** filled with `color.solid`, text in `color.on-solid`, bold, `size.main` tall.
- **Running:** while its action runs, the same button becomes "stop", in the same spot and at the same size.
  The action's progress shows next to it. When the run ends or is stopped, it is the main button again.
  Its hint is then the one on stopping (`stopHint`), or none.
  One made from a command shows the command's key at rest, and can stop its work also while the command itself is off.
- **Keys:** return presses it while the focus is inside the panel or workspace that shows it, unless a text area
  has focus. With the keyboard elsewhere in the window it does too, where nothing nearer has a use for return: the part with
  the keyboard, the main button of its panel, a command of its panel. Any of them can
  leave return alone (`takesReturn`), until the keyboard is on the button itself. While it reads "stop",
  escape presses it only when it has focus. Elsewhere in the window escape already cancels a drag or closes a menu.
- **Spoken:** "export, default button". While running: "stop, button".
</details>

<details>
<summary><b>Toggle button</b></summary>

- **Use it for** a setting that is on or off and takes effect at once, in a bar: snap, loop, mute.
- **Properties:** a name and an `on` *value*, or a command id.
- **States:** off, on (a tick before the name, and the accent colour), each with pointer over, pressed, focus. As an
  icon alone: on, the box is filled with `color.solid`, as the active tool of a strip is. The name is spoken and stands in
  the tooltip.
- **Small**, for a row that has several: as narrow as its word, in `text.small`, filled while it is on as an icon is.
- **Keys:** space or return flips it.
- **Spoken:** "snap, toggle button, on".
</details>

<details>
<summary><b>Tool strip</b></summary>

- **Use it for** a set of tools of which one is active: select, split, slip.
- **Properties:** a list of command ids; `selected` *value*; `names` *value* (shown or hidden); `along`: down or across;
  whether it has the item "hide names", for a second strip over the same values.
- **Look:** each tool is its icon, its name and its key. The active tool is filled with `color.solid`.
- **Hide names** is the last item of the strip: its words alone, which start where the names of the tools do. With names
  hidden, the same spot has a plus and shows them again. Hidden names
  stay in each tool's tooltip and in what is spoken.
- **Keys:** arrow keys move between tools; space or return selects; each tool's own key selects it from anywhere.
- **Spoken:** "tools, group", then "split, 2 of 3, not selected, C".
</details>

<details>
<summary><b>Link</b></summary>

- **Use it for** going somewhere: a help page, a file in its folder, another panel. Not for an action on data.
- **Look:** underlined text in the colour of its `rank`, `color.ink` unless it says another. Under the pointer: `color.ink`.
- **Keys:** return follows it. **Spoken:** "free space, link".
</details>

## Selecting

<img src="Tests/MullionTests/Pictures/choices-dark.png" width="720" alt="A page of choices and ranges in the dark theme. Tick boxes off, on, partly on and turned off. A choice of three, faster, balanced and smaller, with one filled; the same turned off; one that reads mixed; and a list of three where one is marked. Switches off, on, mixed and turned off, each with its word. Sliders at 60% and at 1×, one turned off and one that reads mixed. Progress at 42%, working, paused and finished, an inline problem, and a level meter at minus 6 dB.">
<img src="Tests/MullionTests/Pictures/choices-light.png" width="720" alt="The same controls in the light theme.">

<details>
<summary><b>Tick box</b></summary>

- **Use it for** one yes-or-no setting, or several that do not exclude each other. It takes effect when the user
  confirms the form, or at once in a list of things to show.
- **Properties:** a name; `on` *value*: yes, no, or "some" for a parent of mixed children.
- **States:** off, on (a tick on `color.solid`), some (a dash), each with focus and off.
- **Keys:** space flips it.
- **Pointer:** the name is part of the click area.
- **Spoken:** "source region, tick box, ticked". For some: "mixed".
</details>

<details>
<summary><b>Choice</b></summary>

- **Use it for** selecting exactly one of a few things that are all worth seeing.
- **Properties:** the options (name, and a hint each); `selected` *value*; `shape`: `.row` for 2 to 5 short names,
  `.list` when names are long. With more than 7 options use a select.
- **States:** per option: rest, selected, pointer over, focus, off.
- **Look:** in a row, the selected one is filled and bold. In a list, the selected one has a filled mark in its box.
- **Keys:** arrow keys move the selection. Tab enters and leaves the whole group as one stop.
- **Spoken:** "export preset, group", then "faster export, 1 of 3, selected".
</details>

<details>
<summary><b>Switch</b></summary>

- **Use it for** turning a feature on or off, effective at once: word wrap, snap to grid.
- **Properties:** a name; `on` *value*; or the id of a command that toggles, whose key and hint are in the tooltip.
- **Look:** a track with a square knob at the start (off) or the end (on), and the word "off" or "on" after the
  name. The word is part of the control, so the state never rests on colour or position alone.
- **Keys:** space flips it. **Pointer:** click or drag the knob.
- **Spoken:** "word wrap, switch, on".
</details>

<img src="Tests/MullionTests/Pictures/fields-dark.png" width="720" alt="A page of fields in the dark theme. Text fields empty with a placeholder, filled, with a problem and its message, mixed and turned off; a field taken on return beside a main button greet. Number fields of 30 pt, 140 % with a problem and its message, 0.50, mixed and turned off. Search fields empty, holding fade, and turned off. Text areas with three lines, empty with a placeholder, and turned off. Selects showing lowercase, mixed and turned off.">
<img src="Tests/MullionTests/Pictures/fields-light.png" width="720" alt="The same fields in the light theme.">

<details>
<summary><b>Select</b></summary>

- **Use it for** selecting one of many, where only the selected one needs to be seen.
- **Properties:** the options; `selected` *value*; `label`.
- **Width:** as wide as its longest option. With `.width(.fill)` it takes the room there is: in less than that the option it
  shows is cut, and whole in its tooltip. The menu is as wide as the longest option all the same. With its label beside it, it
  fills where the line of the two was given a width.
- **States:** closed (shows the selected option and an arrow), open (a menu, with the selected option ticked), focus, off.
- **Keys:** space, return or down opens it. In the menu: arrows move, typing jumps to a name, return selects, escape
  closes and keeps the old option.
- **Pointer:** click opens. The menu opens with the selected option under the pointer where room allows.
- **Spoken:** "case, pop-up button, lowercase".
</details>

<details>
<summary><b>Menu</b></summary>

- **Use it for** the list of what can be done here: on right-click, from a select, from a "more" button. It lists
  only what applies to the thing it was opened on.
- **Properties:** items made from command ids (name, key, tick and on/off state come from the command), dividers,
  submenus.
- **Look:** on `color.raised` with an outline in `color.muted`. The item under the pointer or the arrow keys is
  filled. A ticked item has a tick at its start. Keys are at the end.
- **Keys:** arrows move, right opens a submenu, left closes it, typing jumps, return runs, escape closes. The
  command "open the menu for this" (the system's context-menu key, ⌃↩ unless changed) opens the right-click menu
  of the thing with focus. A menu that a value of the app's opened closes for a letter or a digit that starts none of its
  names, and the part with the keyboard gets it.
- **A line that asks for a name** ("save this arrangement") opens a field and its button where another line opens a submenu. The
  keys are the field's then: return takes the name, tab goes to the button and back, escape closes the menu. It is a part of
  the menu and no layer of its own.
- **Pointer:** a menu never opens under a moving pointer by itself, and closes on a click outside. As built: a click
  beside it in its own window does nothing else; one in another window of the app does its work there too.
- **Spoken:** "menu, 5 items", then "lowercase, ticked, 2 of 5".
- **Note:** the menu bar at the top of a Mac screen is the system's and is drawn by it.
</details>

## Entering

<details>
<summary><b>Text field</b></summary>

- **Use it for** one line of text.
- **Properties:** `label`; `text` *value*; `placeholder`; `check`: a block that returns a problem or nothing;
  `commit`: on every key, or on return and on leaving the field; `align`: where in the box the text stands; `spoken`: the name a screen reader says
  where the label is short, as for a number field.
- **States:** empty (placeholder in `color.muted`), filled, focus (ring and cursor), problem (outline in `color.bad`
  and a message under the field with a mark), off.
- **A problem never blocks typing.** The message says what is wrong and how to fix it. It appears when the user
  stops typing or leaves the field, not at the first key.
- **Keys:** the system's own editing keys, selection, undo, input methods, dictation and spelling. Return commits,
  then presses the window's main button if there is one. A field with a block of its own (`onReturn`) runs that in place of the
  button, as to save under the name typed; not while `check` finds a problem, and not on leaving the field. Escape puts back
  the text the field had when it got focus.
- **What is typed stays as it is typed,** in every part that takes text: macOS writes no long dash for two hyphens, no curly
  quotes for straight ones, no phrase for a short form, and corrects or finishes no word.
- **Pointer:** click to place the cursor, double-click for a word, triple-click for all.
- **A value in words** (`onStep`), such as `50% - 12px`: up and down step it as in a number field, and the click that brings
  the keyboard selects all of it. The app answers the text after the steps. At rest it may show a shorter text (`resting`), as
  `28.7 px` for `28.667 px`: the whole one is in the field with the keyboard, in the tooltip and spoken.
- **Spoken:** "title, text field, the spring path". A problem is read out when it appears.
- **Cost:** delay from key press to the letter on screen; memory per field.
- **As built.** The placeholder is drawn in the italic of `font.mono` as well as in
  `color.muted`, so that colour is not the only sign of an empty field (SPEC 13). It is so in a text area and a
  search field too. It stays while the field has the keyboard and nothing is typed, as in the system's own
  fields, so a search field, which shows no label, keeps its name on screen.
- As built: a text at rest or a placeholder that is cut is whole in the tooltip when the pointer rests on the
  box, and a cut label when it rests elsewhere on the field, or on a box whose text fits. A hint of the field's own
  comes before both. A text that is typed in scrolls and is not cut, so it has no tooltip.
</details>

<details>
<summary><b>Text area</b></summary>

- A text field with several lines. It scrolls inside its box, and can grow with its content up to a largest height.
- Return makes a new line; command-return commits.
- **Face:** `font.mono`, or with `face: .prose` the face a paragraph is read in, for a script. `paragraphs` gives single paragraphs
  a rank and bold, as the title lines of a script: in the box while it is typed, and at rest.
- **Spelling:** with `spelling`, words the system's checker does not know have dots under them in `color.bad`. They are looked
  up as the area gets the keyboard and while it is typed in, and stay marked at rest. Nothing is corrected by itself.
- **Cost:** typing delay with 10,000 lines of text in it; only the visible lines are laid out.
- As built: it scrolls inside its box at rest too, by the wheel or the trackpad, and keeps its
  text, its selection, how far it is scrolled and its undo steps while another part has the keyboard. One case
  does not keep how far it is scrolled: an area without the keyboard that gets a box of another size breaks its
  lines anew and shows its text from the start. As built: it scrolls as far as the wheel or the trackpad asks, with
  the keyboard as without it, also over lines that were not shown yet.
</details>

<details>
<summary><b>Number field</b></summary>

- **Use it for** a number, with or without a unit. It is three ways in one control, so a new user and an expert
  each have theirs.
- **Properties:** `label`; `number` *value*; `unit`, shown as it is written; `range`; `step`; `digits` after the point; `align`: `.end` puts the
  number before the unit, at rest and while it is typed in.
- **Ways to set it:**
  1. Type a number and press return. Simple sums work: `30+12`, `1920/2`. `reads` takes another way to write it, such
     as `2:00` for a time: it is asked for a text that is no number and no sum.
  2. Up and down arrows change it by one step. With shift: ten steps. With option: a tenth of a step.
  3. Drag sideways on the field. The pointer shape shows that it will drag. Shift and option work as above.
- **Pointer:** the click that brings the keyboard selects the whole number, so typing replaces it. A click after that places
  the cursor. A double click on its name puts back what the app says, where it says so (`resets`); so for a text field.
- **Return** keeps the keyboard in the field. Inside a part with `leavesOnReturn` a text that is taken gives it back to the
  part that had it before, for every field of one line.
- **States:** rest, focus, dragging, problem (a text that is no number, or one outside the range), off.
- **Out of range:** a number outside the range is held at the nearest one the range has, on return and on leaving the field, and
  the field shows and says that one. While it is typed, the message under the field names the range, as it does for a number
  that the app itself set outside. The app can hear of it (`onHeld`). Nothing works with a number the user has not seen: the
  press, the key or the command that takes it finds the field refusing it (`refused`), and the next one works. Changed on 2026-12-29: before, such a number was refused and the old one
  stayed. The first app built with the kit has it as its rule: "A value outside what the property allows is held at the
  nearest allowed one, and the field shows that."
- **Escape** while typing or dragging puts back the old number.
- **Return** on a text that is not taken does not press the main button, which would go to work with the old number. Nor does
  the return that holds a number at the end of the range: the user sees it first, and the next return presses the button.
  A colour field does the same. The button itself and its key still press it.
- **Spoken:** "height, 30 points, stepper". Changes are read as they happen.
- **As built.** A text with a problem the user has not been shown yet, left with tab or a
  click, stays in the field with its message, and the reader hears the message; the number stays the old one.
  Back in the field the text is there to fix, and escape puts back the number. A problem the user was shown
  already, after return or a pause in typing, goes when the field is left, and the number shows again. A
  field whose things differ does the same. A number shows `digits` after the point, and one more only for a
  tenth of a step that those would not show: ⌥↑ twice on 30 in a field of no digits and a step of 1 shows
  "30.2", and "1/3" typed in a field of two digits shows "0.33". It is spoken as it is shown. What was typed and
  not yet taken is where an arrow key and a drag start from, held in the range as above. Escape in a drag on things that differed gives each its own number again. At rest its role
  is a stepper's. While it is typed in, it is read as a text field, so that each typed character and the cursor
  are read, and it says "stepper" as its role words, with its name and its value with the unit.
</details>

<details>
<summary><b>Search field</b></summary>

- A text field with a search icon at its start and a clear button at its end once it has text.
- **Property:** `short`, for a title bar: its icon alone while it is empty and has no keyboard. A press, tab or the app's find
  command opens it, in the free room of the bar.
- It filters as the user types, after a short pause. Escape clears it; a second escape leaves it.
- **Spoken:** "search commands, search field", and the number of results when it changes.
</details>

<details>
<summary><b>Key field</b></summary>

- **Use it for** recording a shortcut. The shortcuts editor is built on it.
- **States:** shows the current key; recording ("press the new keys"); clash (names the command that has the key
  and offers to take it over or keep the old one); refused (a key macOS keeps for itself, with the reason).
- **Keys:** return or space starts recording. The next key combination is taken. Escape cancels. Delete removes
  the shortcut.
- **Spoken:** "shortcut for split clip, command K, button".
- **As built.** A field the app gives no way to take a key over refuses a key that a command of
  the app has, with the command's name, and goes on listening: "⌘Q is the key for Quit demo. Choose another key."
  Only the commands of the window and the app count, not a panel's: the field does not know which place its key
  is for. An app that records the keys of a panel's commands gives the field its way to take a key over
  (`clash`).
</details>

<details>
<summary><b>Colour field</b></summary>

- **Use it for** selecting a colour.
- **Look:** a square of the colour, then its value as text.
- **Ways to set it:** type a value (hex or r, g, b); choose a token of the current theme from a menu, so the colour
  follows the theme; or open the system's colour picker.
- **Spoken:** "fill, colour, accent" or "fill, colour, red 198, green 255, blue 0".
- **As built.** At rest its role is a colour well's. While its value is typed in, it is read as
  a text field, so that each typed character and the cursor are read, and it says the role words of a colour
  well, with its name and its colour.
</details>

## Ranges

The picture is with [Selecting](#selecting).

<details>
<summary><b>Slider</b></summary>

- **Use it for** a value in a range where feel matters more than the exact number: volume, zoom, opacity.
  Where the number matters, use a number field, or put one beside the slider.
- **Properties:** `number` *value*; `range`; `step`; `marks` (ticks at given numbers, which the knob snaps to);
  `shows`: the number at its end, which can be clicked and typed. As built: `labelled()` draws its name
  before it, `labelled(above: true)` over it; so for a meter, a choice and a key field.
- **States:** rest, pointer over, dragging, focus, off.
- **Keys:** left and right change it by a step; with shift, ten steps; home and end jump to the ends.
- **Pointer:** drag the knob, or click the track to move the knob there. Double-click puts back the default. Escape while it is
  dragged puts back the number from before, and the rest of the drag does nothing.
- **Spoken:** "opacity, 60 percent, slider".
- **As built.** The ends of the track stay where they are while the slider is worked, by
  drag, key, typed number or double click. The number the app gets is rounded in the slider's own range, to
  the digits of the low end and of half a step (a billionth at the finest), not to the digits of the written
  number: in 0 to 100 by 1, "33.33" typed is taken as 33.3 and "99.99" as 100, and a step of 0.1 gives 0.3, not
  a float's long tail. The rounded number shows at once where it was typed, and the screen reader is given it.
  A number the app sets is kept as it is. When it is written wider than every step, half step, end, mark and
  the default, as 12.25 in 0 to 100 by 1, the room for the number grows the first time it shows, and the line
  stays that much shorter from then on. A click on the number and leaving it again, with nothing typed, sets
  nothing. While it is open for typing it shows a number that is set from elsewhere, and a press on the track ends
  the typing: the knob goes to the press, and what was typed is dropped.
</details>

<details>
<summary><b>Progress</b></summary>

- **Use it for** work that takes longer than a moment. It sits where the work was started.
- **Properties:** `done` *value* from 0 to 1, or unknown; `note` *value*: what is happening and how long is left;
  `paused` *value*; `failed` *value*: what went wrong and what to do next, while the work has failed.
- **States:** known (a bar and a percentage), unknown (a block that moves, with the word "working"), paused,
  finished, failed (an inline message takes its place).
- **Reduced motion:** the unknown block stands still; the word stays.
- **Spoken:** "exporting, 42 percent, 2 minutes left". Read at steps, not on every change: at every quarter of
  the way and when the state changes. A failure is said at once.
- **Cost:** it redraws at most a few times a second, however often its value is set.
</details>

<details>
<summary><b>Meter</b></summary>

- **Use it for** a level that changes all the time: sound, memory in use, disk space.
- **Properties:** `level` *value*; `range`; `zones` (where warn and bad begin); `shows`: its number.
- **Look:** segments filled up to the level, in `color.accent`, then `color.warn`, then `color.bad`, with the
  number beside it. The zones are also positions, so the level reads without colour.
- **Spoken:** "level, minus 6 decibels", on request, not on every change.
- **Cost:** one small area redrawn per update, at most once per frame, and never while the window is hidden.
</details>

## Collections

<img src="Tests/MullionTests/Pictures/lists-dark.png" width="720" alt="A list of four rows with counts, one selected; a tree with fold arrows and three levels, one row selected; a table of three columns, name, kind and length, sorted by name with an arrow, one row selected. Below, an empty state with a dashed outline and a button add a task, and a long list of rows.">
<img src="Tests/MullionTests/Pictures/lists-light.png" width="720" alt="The same list, tree and table in the light theme.">

True of all three:

- **Only the rows in view exist.** 100,000 rows cost what 100 cost (`SPEC.md` section 15).
- **What the app selects is brought into view**, as what the arrow keys select is.
- **Rows are `size.row` tall** unless the app gives another height. All rows of one collection have one height, so
  the scroll position never has to be guessed.
- **Selecting:** `selected` is a *value*: none, one, or many. Click selects. Command-click adds or removes one.
  Shift-click selects the range. Arrow keys move; with shift they extend. Command-A selects all. As built: where rows can
  be dragged, a command-click selects when the button is let go, so that command can be held for the drop. A drag takes
  the row under the pointer, with the selected ones only where it is one of them.
- **Look of a selected row:** filled with `color.solid` and bold while the collection has focus; `color.tint` with
  accent text while it does not.
- **Typing jumps** to the first row that starts with what was typed, only where the app turned on `typeToJump`.
  It is off by default, so letter keys reach the window's commands. As built: it takes the keys that write, letters, digits
  and signs, also with shift, and within a name space and delete, which takes the last letter back. A key with ⌥, ⌃ or ⌘
  and every other key go on to the commands.
- **Right-click** opens the menu for the selected rows, or for the row under the pointer.
  As built: asked for by the keyboard, it is the menu for the selected rows; with none selected, for the row the
  keyboard is on, which is then selected, or for no row. Where there is no menu, nothing is selected.
- **Dragging rows** to reorder or move them is on when the app allows it. The same is offered as "move up" and
  "move down" commands. As built: rows that are dragged to an edge and rest there scroll the list a row at a time, until
  the drag moves on or there is no more. So does whatever is dragged over a list or a scrolled area.
- **Empty:** an empty state (see Messages), never a blank box.

<details>
<summary><b>List</b></summary>

- **Use it for** a set of things in one column, or in as many as fit: small pictures of presets.
- **Properties:** a `ListValue`; how a row is drawn (usually a text, a note at its end, an icon at its start);
  `selected`; `onOpen` (return or double-click); `columns`, the least width of one thing where several stand side by side.
- **With `columns`** its things stand side by side, as many as the width has room for, all equally wide. Up and down go
  from line to line, left and right from one to the next, past a line's end too. In another width the chosen one stays in
  sight.
- **Names** are typed in their rows where the app allows it (`takesNames`, with a `RowName` in the row), as a new folder's is at
  once. Return begins it, and so does a click on the name of the one row that is selected: not the click that selected it, nor
  the one that brought the keyboard or the window. Where a double click opens a row, that click waits for the second, and ⌘↓
  opens from the keyboard. Return takes the name, as one step of undo, and so does leaving the row; escape keeps the old one;
  tab takes it and leaves the list. An empty name is not taken. The field stands in the row, on the ground of a field.
- **Spoken:** "kinds, list, 4 items", then "label, 3, 2 of 4, selected".
- **Cost:** scrolling 100,000 rows, also side by side; one row inserted in the middle; memory against a 100-row list.
</details>

<details>
<summary><b>Tree</b></summary>

- **Use it for** things inside things: parts of an element, folders.
- **Properties:** as a list, plus how to get the children of a row, and `open` (a *value*: which rows are unfolded).
- **Look:** each level is indented by one step. A row with children has a fold arrow at its start, in the same spot
  whether it is folded or open.
- **Keys:** right unfolds a row or goes to its first child; left folds it or goes to its parent. Option with the
  arrow does the same for everything below.
- **Children are asked for when a row is unfolded**, not before.
- **Names** are typed as in a list.
- **Spoken:** "title bar, level 2, expanded, 2 of 3".
</details>

<details>
<summary><b>Table</b></summary>

- **Use it for** things with several properties worth comparing.
- **Properties:** as a list, plus columns: a title, how its cell is drawn, its alignment (numbers to the end), if it
  sorts, its smallest width; `sortedBy` *value*.
- **The heading row** stays in place while rows scroll. Click a heading to sort by it; click again to turn the
  order around. The sorted column shows an arrow. Drag a heading's edge to size it, drag the heading to move the
  column, right-click the heading row to show or hide columns: every column is listed there with a tick.
- **Cells can be edited** where the app allows it: return or double-click starts, return commits, escape cancels,
  tab goes to the next cell.
- **Keys:** as a list, plus left and right between cells when editing is on.
- **Spoken:** "clips, table, 3 rows, 3 columns", then "intro take 3, voice, 00:48, row 2 of 3". A heading: "name,
  sorted ascending, column heading".
</details>

## Window parts

<img src="Tests/MullionTests/Pictures/panels-dark.png" width="720" alt="A window titled mullion demo, with the note document, saved 21:14, a layout button and three workspace tabs, edit, design and export, design filled. Below, three panel areas divided by lines: on the left the panel kinds with four rows and an add button, and under it the panel themes, folded; in the middle two panels stacked as tabs, stage and motion; on the right the panel parts. A status line at the bottom says saved.">
<img src="Tests/MullionTests/Pictures/panels-light.png" width="720" alt="The same window in the light theme.">

<details>
<summary><b>Title bar</b></summary>

- `size.bar` tall, on `color.card`. From its start: the system's window buttons, the title in bold, an optional
  note in `color.muted` (a document name, "saved 21:14"), free room, the app's own parts, workspace tabs.
- With `window.frame` set to `drawn` (`SPEC.md` section 4), the system's buttons are gone and three square line
  buttons end the bar: minimise, zoom, close. They are `size.target` wide, have the states of a bare button, and
  close turns to `color.bad` under the pointer.
- The app can give the title a command. It is then a button in the same place, with a line under it while the pointer is over
  it, reached by tab first and spoken with the command's name. While the command is off it is a title and moves the window.
- Dragging its free room moves the window. Double-click does what the system setting says (zoom or minimise).
- **Spoken:** the window's title. The parts in the bar are reached by tab like any others. The drawn buttons are
  spoken as "minimise, button", "zoom, button", "close, button".
- As built: the drawn buttons are no stops of tab, as the system's buttons are not: their keys are ⌘M, ⌘W and
  the window menu's zoom. Under the pointer and held they have a bare button's fill and an ink outline, and close's
  outline and mark turn to `color.bad`. Zoom is off in a window that cannot be resized, and minimise in full
  screen, where zoom takes the window out of full screen as the system's green button does.
</details>

<details>
<summary><b>Panel</b></summary>

- **Use it for** a titled area the user can fold, move and hide (`SPEC.md` section 8).
- **Properties:** `id`; title; `count` or `note` *value*; `leading` (parts after the title and its count or
  note); `actions` (parts at the end of its title bar); content;
  `folded` *value*; `hidden`: it starts hidden; `smallest` size; `padding`: the room round its parts; a menu with move, float, hide and help.
- **Title bar:** `size.head` tall. The fold arrow comes first and never moves. Actions in a `Row(wraps: true)` go on in lines under
  the first where the bar is too narrow; the title, the tabs and what leads stay in the first.
- **States:** open, folded (only its title bar; the arrow points along the reading direction), floating, hidden.
- **Keys:** with focus on the title, space folds and unfolds. "Next panel" and "previous panel" are commands. After a click on
  the title or the arrow, every key is for the commands of the panel, until a key brings the keyboard to the title. So it is
  when the app shows, hides or brings forward a panel and the keyboard was not on a title.
- **Spoken:** "kinds, 3, group, expanded". The fold arrow: "fold kinds, button".
- **Cost:** a folded or hidden panel costs no layout, no drawing and no watching.
</details>

<details>
<summary><b>Tabs</b></summary>

- **Use it for** panels that share one area. Only the front one is shown and only it does work.
- **Look:** the fold arrow, then names in a row with a line between them. The front one is bold with a line of `color.accent`
  under it. Each name keeps its place whatever is in front. How many show follows from the width of the bar alone, beside the
  widest actions of the panels in the stack; the others are in a menu after them. A front one that is not among the first takes
  the place of the last. The count or the note of the front one starts after the names, as after the title of a panel that is
  alone, and is cut to the room that is left.
- **Inside a panel** (`style: .row`) they are a boxed row, as a choice is, without an arrow: the panel around them folds. The
  row stands `space.6` from the edges, so that panel has no `padding` of its own. Under it is a gap of `space.4` and a line from
  edge to edge: they stay where they are when the parts under them scroll.
- **Keys:** left and right change the front tab; space folds the stack and opens it. After a click they are for the
  commands of the panel, as with a panel's title. **Pointer:** click to bring to front; drag a tab out to unstack.
- **Spoken:** "stage, tab, 1 of 2, selected".
- **As built:** a stack folds as one, and a tab that is brought to its front opens it.
- **As built:** a panel dropped onto a stack comes to its front. The drop is a new act, not an
  undo, and the panel just dropped is the one being worked with.
- **As built:** a value of the app's names the tab in front, both ways (`Tabs(front:)`). Set, it moves no keyboard. The value is empty while none of the panels shows, and
  so while the stack is folded: the app then brings any of them back by its name, also the one that was in front.
  Each stack has a value of its own: one that two share says what the last of them did.
</details>

<details>
<summary><b>Split</b></summary>

- **Use it for** areas side by side or above each other with a movable line between.
- **Properties:** the areas, each with a smallest size, a starting share, and whether it may fold when squeezed.
- **The line** is `line.thin` wide to look at and `size.target` wide to grab. The pointer shape changes over it. Beside a
  panel's title bar it is as wide as it looks: all of the bar is the bar's.
- **Keys:** the line can take focus; arrow keys move it by a step, and home and end move it to its limits.
- **Pointer:** drag to resize; double-click for the default sizes.
- **Spoken:** "splitter between kinds and stage, 190 points".
</details>

<details>
<summary><b>Scroll</b></summary>

- Scroll bars are thin, in `color.edge`, and show while scrolling or when the pointer is over the area, as the
  system setting says. They can be dragged. The track is `size.target` wide to grab.
- **Keys:** arrows, page up and down, home and end. Scrolling follows the keyboard focus so it is never off screen.
- **What follows a choice:** a part may ask to come into view when a press or a key in the same area changed a value. The area
  moves as far as it takes, what was pressed stays in sight, and nothing moves under a pointer that is down or before a
  second click that means something.
- **Cost:** scrolling moves what is drawn already; only newly shown strips are drawn.
- **As built:** a strip is 128 points long. An area whose content fits its view, whose view is
  shorter than one strip, that holds a list, tree or table, or that lies inside another scrolled area or under a
  later part of a stack, has no strips: the window draws it, and a scroll draws its view again. Strips that
  something lies over are let go of when the system is short of memory, and drawn again when they show.
</details>

<details>
<summary><b>Status line</b></summary>

- `size.status` tall, at the bottom of a window, on `color.card`, in `text.small`.
- **Use it for** the hint (see Messages), short results ("saved", "3 clips moved"), and a few facts at its end
  (position, zoom). It is the place for what a toast would have said.
- **Spoken:** changes are announced without moving focus.
</details>

<details>
<summary><b>Layout menu</b></summary>

- A ready-made button and menu (`SPEC.md` section 8): every panel of the workspace with its state, saved
  arrangements, "save this arrangement", "reset this workspace".
- **States of a panel row:** shown (a tick), folded (a dash and the word "folded"), hidden (no mark). One that floats has a
  tick and the note "in its own window", and choosing it brings that window to the front.
- A panel whose area folded for want of room is folded here too. Choosing it brings it, and another area that may fold gives
  way.
- After "reset this workspace", that item reads "undo reset" until the layout changes again.
- "Save this arrangement" opens a small field for its name beside that line, as a line opens its submenu. The next number, "arrangement 2", stands there
  selected: return keeps it, or what is typed over it. Escape and a press beside the field keep nothing. A name that another
  arrangement of the workspace has is refused under the field, whatever its capitals.
- Commands that the app adds stand at the end, under a divider, as the lines of any menu.
- On a page, which has no panels, the button stays in its place, turned off.
- The button has an outline. It stays lit while the menu is open, and the menu closes from the same button.
- **Spoken:** "layout, menu button", then "history, hidden", "mixer, folded", "media, shown".
</details>

<details>
<summary><b>Workspace tabs</b></summary>

- Names in a row at the end of the title bar, with a line before each, from the top of the bar to its foot and up to the
  window's edge. The current one is filled with `color.solid` and bold.
- **Keys:** a command per workspace, and "next workspace". On a trackpad, a sideways swipe on the title bar, which the app can
  let the user turn off (`swipes`).
- A page has no tab. While one shows no tab is marked, and the right key goes to the first.
- **Spoken:** "design, tab, 2 of 3, selected".
</details>

## Messages

<img src="Tests/MullionTests/Pictures/messages-dark.png" width="720" alt="An empty state that says no recordings yet, with a button that brings them in; three inline messages marked note, check and problem, the check with a dismiss button and the problem with the link free up space; a row of buttons, one of them turned off; and a status line that says nothing was removed.">
<img src="Tests/MullionTests/Pictures/messages-light.png" width="720" alt="The same parts in the light theme.">

There is no toast (`SPEC.md` section 14).

<details>
<summary><b>Hint</b></summary>

- A part for the status line. It shows, in bold, the name of the control under the pointer or with focus, and then
  what it will do. While dragging, it says what letting go will do. With nothing under the pointer it shows the
  app's own line. A new line of the app is shown at once, whatever the pointer rests on, until the pointer moves or tab
  goes on: what happened comes before what would happen. As built: a problem of the settings file shows here while the app's own line is
  empty and nothing is pointed at, and a screen reader hears each problem once: the app's own line comes before it.
- As built: a line that is cut is whole in its own tooltip. The pointer on the line changes nothing in it: a new
  message shows there at once.
- A line of a control is in the theme's case, also where the control has no name. The app's own line is shown as it is written, for a
  name of the user's in it, or in the theme's case while the app says that it is a sentence (`verbatim`).
- It changes without motion and never grows the status line.
</details>

<details>
<summary><b>Inline message</b></summary>

- **Use it for** something the user should know, placed beside what it concerns.
- **Properties:** `kind`: `.note`, `.warning`, `.problem`; the text; one next step (a link or a button); whether it
  can be dismissed.
- **Look:** an outline in `color.line`, `color.warn` or `color.bad`; a mark and the kind as a word in bold; the
  text; the next step at its end. Where the text needs more lines beside it, the lower of the two ways is taken: at the end,
  or under the text with the button that dismisses. A next step that has no room beside the text is always under it.
- **It stays** until its cause is gone or the user dismisses it. It never disappears on a timer.
- **Spoken:** "problem: export stopped, the disk is full. Free up space, link." Announced when it appears.
</details>

<details>
<summary><b>Empty state</b></summary>

- **Use it for** an area with nothing in it yet.
- **Look:** a dashed outline, one bold line that says what is missing, one line that says what to do, and the
  button that does it.
- When the area can take a drop, the whole area takes it, and the outline turns to `color.accent` while something
  is dragged over.
- As built: a press in it, beside its button, lets the focus go, in an empty collection too.
- As built: both texts wrap in a narrow area, each line in its middle. The button is never cut, so the smallest width of the
  area is the same whatever the texts say.
- **As built:** what is dragged is rows of a collection that allows it, something out of a custom part, or files of
  another app. Any part takes them with `takesDrops(hint:drop:)`, and its whole box is outlined meanwhile. A custom
  part shows the place itself. Rows that can be dragged out and not moved go to what another row of their list holds
  too, such as a folder. `takesRows(hint:_:)` makes an empty state take rows; the hint says what letting go will do, and the app is told the
  collection's name and the rows' places. A drag is never the only way: the area keeps its button.
</details>

<details>
<summary><b>Tooltip</b></summary>

- Made by Mullion for every control that has a hint: the name in bold, the key, and one line.
- It shows after the pointer rests, and at once on keyboard focus when the user moves by keyboard. It goes when the
  pointer leaves or a key is pressed. It never covers the control it belongs to and never takes a click.
- As built: after the first tooltip the next ones show at once while the pointer moves along a row, also over a gap, until
  something is pressed or the pointer was on nothing for as long as the first one waited. The things of a custom part each
  wait. An app can let its user turn tooltips off; the hint and what is spoken stay.
- As built: the hint and a tooltip that shows say what their part says now. A command that goes off or on, or a text
  that changes, under a pointer that rests changes them with the next frame.
- As built: a text longer than the window has room for beside its part ends with "…" in the tooltip too.
- **Spoken:** the hint is part of the control's description, so nothing extra is announced.
</details>

<details>
<summary><b>Dialog</b></summary>

- **Use it for** one thing only: a choice that cannot be undone. Never for news, and never for a form. A form
  opens in the window, in a panel or in a tool window.
- **Properties:** the title; the body; the name of the safe button; the name of the acting button; whether the
  choice destroys something; `shown`, a value that is true while it is open; the action of the acting button.
- **It is a part**, not a window: it stands among the parts of the window it is asked in, takes no room there,
  and lies over that window while `shown` is true. It opens only while a press or a key of the user, or a command
  run by one, is handled, or while a window's `onClose` runs (`SPEC.md` section 4). A `shown` that turns true at any
  other moment opens nothing, reads false again, and the mistake is said on the error output. As built: it is a mistake of the app's (SPEC 16): a debug
  build stops; a release build opens nothing, tells `App.mistake(_:)` and writes the error output.
- **In a panel that is folded, hidden or behind another tab,** or in a workspace that does not show, it opens too: over the window
  whose key or press asked, once that is over.
- **Look:** on `color.raised`. A title that asks the question. A body in `font.prose` that says what will happen.
  Buttons at the end: the safe one first, the acting one as the main button, named by what it does ("delete",
  never "ok").
- **Keys:** escape is the safe choice. Return is the main button, except where it destroys something: then the main
  button must be reached and pressed on purpose. Tab stays inside the dialog.
- **The window behind** is dimmed and takes no input until the dialog closes. Focus returns to where it was.
- **Spoken:** "delete 3 saved elements? dialog", then the body.
</details>

## Ready-made tools

<details>
<summary><b>Command search</b></summary>

- One key opens a field over the window. Typing filters every command by name; the letters that matched are marked.
  Each row shows the name, its group and its key. Return runs the first or the selected row. Escape closes.
- Commands that cannot run now are listed last, dimmed, with the reason in their hint.
- Commands the app hides for a simpler view can be listed too, under those that can run: with where they are in the place of
  their group, and without a key. Choosing one gives them back first.
- **What is found:** first the names that hold what was typed side by side, then those with every typed word, whatever their
  order: "add a card" finds "Add card" too. Where no name holds it side by side, as for a question, those with the most of the
  typed words: "how do I fade" finds "Fade the sound". Small words such as "how" and
  "the" do not count; they are a text of the table, for a translation. Names that only hold the letters somewhere apart are
  listed after all others, also after the app's own rows.
- It is the new user's way to find a command and the expert's fast way to run one.
- An app can add sources: rows with a name, a group and an action, listed under the commands, such as help pages.
- **Cost:** opening it and filtering 2,000 commands per key press.
- **As built:** it lies wholly inside the window's content, as wide as the window allows. In a
  short window the gap above it shrinks and fewer rows show; the arrow keys and the wheel move the list, and the
  line under the rows, with the hint or the reason of the row the keys are on, always shows. Where not even one
  row fits, none shows, and the keys still move through the rows and say each one; the line then gives the name
  of the row the keys are on before its hint or reason, whatever the name's length. The hint or the reason is
  never cut: it takes as many lines as it needs, the search grows at its foot, and in a short window the rows
  give way to it. A window lower than the field and that line together grows to hold them while the search is
  open, also when its frame is set from outside, as the system's tiling sets it, as a window grows with its content's smallest size (spec section 4). When the
  search closes, the window has the size and place it was last given by anyone but the search: a person, a
  command, the app or the system, before the search opened or while it was open. A window moved while the search
  is open stays under the top it was moved to. A zoom comes back to the size given, and that size is kept between
  runs. A name too long for its row is cut, and the letters of it that
  show keep their marks; the line under the rows then gives the whole name of the row the keys are on, before
  its hint or reason, so the keyboard reaches it, as the pointer does by lighting the row under it. The pointer
  resting on a cut name also shows the whole name in its tooltip (spec section 10), under that row and over the
  rows after it, never over its own. Where the line gives a name, the screen reader's text of the line gives it
  too, as the keys say the row: the name, then the hint or reason. Asked for in a tool window, the search opens in
  a main window, and not in one that shows a dialog, which is answered first.
</details>

<details>
<summary><b>Shortcuts editor</b></summary>

- A table of every command: group, name, keys (up to two). A search field that finds a command by name or by key,
  such as `⌘K`. A key field per key. A select for the shortcut set.
- A clash is shown on both rows with the other command's name. "Reset this key" per row, "reset all" for the set.
- Sets are text files of id and key; they can be exported and imported.
- A line over the table counts the commands, those with a key and, in a set of the user's own, those the user
  changed. "Show changed" lists only these. "Duplicate", beside the select, makes a copy of the set in use and uses it.
- As built: the name of a command is cut last. Where one would be cut, the other columns give it what they do not need,
  and that of the clashes is not there while nothing clashes. It comes with the first clash, or from the menu of the columns.
- As built: a command counts as changed when its keys are others than in the set the user's own was copied from, also
  when it lost a key to another command. With nothing changed, "show changed" is off.
- As built: the menu of a command goes to its key field or puts its first keys back.
- As built: an app with a settings window of its own reads `ShortcutsEditor.isChanged` and calls `ShortcutsEditor.reset()`.
- As built: in the search field, return goes to the key field of the selected row or the first
  found, and down to the table on that row, as command search takes the same keys. A row that is given a key the
  search no longer finds stays, with the keyboard on its field, until the search changes.
- As built: a key is one command's in each place, the window or one panel. The editor asks before a key is taken
  from a command of the same place, takes it from that command only, and shows a clash on the rows of that place.
  A panel's command and a command of the window or of another panel keep one key with no question.
- As built: a key taken over stays with the command it was given to until that one is reset. The command that had it
  shows no key and no clash, and its "reset this key" is off where it has nothing else to put back.
</details>

<details>
<summary><b>Theme picker</b></summary>

- A choice of "follow the system", with a select for the day theme and one for the night theme, and every theme
  found, each with a small sample of its colours. A choice of four text sizes (`text.steps`). A "more contrast"
  switch. A theme that fails the contrast floors is marked with a note that says which pairs fail.
- As built: each control has its line for the status bar and the tooltip. The menu of a theme makes it the theme of the
  day or of the night, and the app follows the system from then on. The two selects are off until the app
  follows the system, and say so.
</details>
