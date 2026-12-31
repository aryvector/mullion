# Changelog

Mullion follows semantic versioning. Before 1.0, a minor version may change what is public.

## Unreleased

- New: `Workspaces.layoutMenu(adding:)` puts commands of the app at the end of the layout menu.
- New: `Command.hide(while:listedAs:showing:_:)` hides commands and lets command search find them: a row says where each is, and
  choosing it goes there and runs the command.
- New: `Window(kind: .screen, on:)` covers another screen of the Mac while the app's work goes on where it is. `Screen.free` lists
  the screens that have none of the app's main windows on them.
- New: `ShortcutsEditor.isChanged` says whether a shortcut set is in use that gives other keys than the commands' own, and
  `ShortcutsEditor.reset()` goes back to those: for a settings window of the app's own.

## 0.7.0

- New: `ListValue.row(at:)` is the row at a place that is a value of its own, as a reading that follows both: what stands beside
  a list for its chosen row has the right name also after the row was renamed.
- New: `App.tokensVersion` says that the app's tokens are others now: a theme made or changed while the app runs is there at
  once, in the theme picker and on the window that wears it.
- New: `Select(tried:)` holds the option that is lit in the open menu, so that an app can show what it would do. It is nil once
  the menu is gone, whatever closed it.
- New: `CustomPart.keyboardLeft()` tells a custom part that the keyboard went to another part, or to none.
- New: `Picture.Fit.stretch` pulls a picture to its box. A `switch` over `Picture.Fit` needs the new case.
- New: `List(columns:)` puts the things of a list side by side, as many as the width has room for: small pictures of presets.
  Left and right go from one to the next, up and down from line to line.
- New: `Command.hide(while:_:)` takes commands away for as long as a value is true, from the menus, command search and the keys.
- New: `Command.whileHeld(_:)` hears the key of a command go down and come up, for something that lasts while it is held.
- New: `Hint(verbatim:)`: while it reads false, the app's own line is a sentence, shown in the theme's case.
- New: a screen reader knows a timeline as one: `ReaderItem.Role.layout` and `.layoutItem` tell an area and the things in it,
  `ReaderItem(actions:)` gives a thing more to do than a press, and `ReaderItem(kind:)` lets the reader jump from one of a kind to
  the next. `CustomPart.next(of:after:forward:named:in:_:)` brings on one that does not show, and `CustomPart.kinds` names what
  can be jumped to while none of it shows.
- New: the name of a thing is typed in its row of a list or a tree: `RowName` marks it, `List.takesNames(asks:_:)` and
  `Tree.takesNames(asks:_:)` take it, and a new row can ask for its name at once.
- New: `TextArea(face:spelling:paragraphs:)`: a text area in the face a paragraph is read in, with dots under words the
  system's spelling checker does not know, and with a rank and bold for single paragraphs (`TextArea.Paragraph`).
- New: `Button.whileHeld(_:)`: a button that acts for as long as it is held. `whileHeld()` does it for the button of a command
  with `Command.whileHeld(_:)`.
- New: `Painter.fill(_:_:rounded:)` and `Painter.outline(_:_:width:rounded:)` give a box of a custom part the corners that
  Mullion's own controls have in the theme.
- New: the actions of a panel's title bar go on in a second line, in a `Row(wraps: true)`.
- New: a line `"preset.*"` of a `Menu` stands for every command whose id begins so as the menu opens, as in a `BarMenu`: with
  `Command.each`, a line for each row of a list.
- New: `ToggleButton.small()` is as narrow as its word and filled while it is on, for "mute" and "solo" of each row.
- New: `Text.onPress(when:_:)` makes a text that can be pressed and looks as the text does. `Rank.problem` is the colour of a
  problem. A `switch` over `Rank` needs the new case.
- New: `Part.comesIntoView(with:)` scrolls a part into view when a press or a key in the same scrolled area changed a value, as
  the fields under a list that follow its chosen row.
- Changed: controls, messages, menus, tooltips, dialogs and the focus ring are drawn with the token `radius`. It is 0 in the
  bundled themes, which look as before. A theme file that set it had square corners until now.
- Changed: "Save This Arrangement" asks for a name in a small field beside its line. The next number stands there: return keeps it as
  before.
- Changed: in a bar of tabs the count or the note of the front panel starts after the names, as it does after the title of a panel
  that is alone. It stood at the far end, before the actions.
- Changed: a line of a `Menu` reads what `Command.menuName` gives as the menu opens, as the line of the menu bar does.
- Changed: a change in a list of `Command.each` makes only the commands of that list again, tells only their controls and
  touches only their lines of the menu bar. The app's `commands` are not asked for again.
- Fixed: a text that wraps, in a row beside a part that wraps too and has a smallest width, as a form with fields, kept the
  lines of a wider place and ran out of its own.
- Fixed: the tooltip of a control that a key's command passed on its way to a text stayed over that text.
- Fixed: an area with `hugs` that had grown was as short as its parts again after another workspace had shown, and at the next
  start. It is as long as it was, until its split has another width.
- Fixed: the hint of a part without a name kept its capital in a theme of small letters, in the status line and in its tooltip.
- Fixed: a dialog in a panel that is folded, hidden or behind another tab, or in a workspace that does not show, did not open,
  and nothing said so. It opens over the window whose key or press asked.
- Fixed: a button, a tick box, a switch or a tool made from a command of workspaces ("next workspace", "layout") stayed on where
  that command could not run. It goes off with it and says why. "Next workspace" is off where there is no other.
- Fixed: a window that grew for a message, or for other content that needs more height for a while, kept that height after it was
  gone. It gets the height it was given back, and is remembered by that one.
- Changed: after undo and redo every value of the step holds what it held then, also one that your app sets in an `onChange`
  whenever another value changes. Before, that `onChange` could overwrite it.
- Fixed: undo and redo told what shows a value of a step before the other values of it were back. An app that read the chosen row
  of a list there named another one after ⌘Z, or ended. All of a step is back before anything is told.
- Fixed: with an empty `text.heading.prefix` a heading started a space further in than what stands under it.
- Fixed: undo of an older step lost a change that was made outside a command since. Redo brings it back.
- Fixed: the layout menu stayed open over another workspace that came to show, with the lines of the one before.
- Fixed: a window's title with a command that was cut did not show its whole text in the tooltip.
- Fixed: to a screen reader the line of a split in a workspace kept the first title of a panel whose title follows a value.
- Fixed: a menu kept a divider at its end, or two together, where the commands of a group were not there.
- Fixed: a button, a tick box and a switch whose command had gone from its list still showed its key and the reason it had been
  off for.
- Fixed: macOS changed what was typed into a field: two hyphens into a long dash, straight quotes into curly ones, a short form
  into its phrase. What is typed stays as it is typed.
- Fixed: the focus ring was not seen on a part filled with the accent, where it stands inside the part: the chosen tool or the
  current workspace at the window's edge, and the boxed tabs in a panel anywhere. It is in `color.on-solid` there. A tick box
  at the edge keeps its ring outside, so that it does not lie on the tick.
- Fixed: a piece of the focus ring of a part in a scrolled area could stay on the screen when the area scrolled.
- Fixed: command search did not list a name with all the typed words, "Add card" for "add a card", where another name held the
  typed letters side by side.
- Fixed: a mover of a custom part that a scroll brought further into view showed its old drawing, stretched.
- Fixed: the focus ring of a part at the window's edge was cut off there. It stands just inside, as at the edge of a scrolled
  area.
- Changed: the fold arrow of a panel inside another panel says "Hides what is under this title."
- Fixed: ⌘W right after a press in a tool window or a floating panel closed the main window, and with it the app, where the
  part pressed needs no keyboard. It closes the window that was pressed.
- Fixed: a part that wrote a value while it was drawn, as one that tells its own width does, could leave a piece of what went
  with that value on the screen.
- Changed: a number typed outside the `range` of a `NumberField` is held at the nearest one the range has, and the field shows
  it. Before, it was refused and the old number stayed. `refused` stays true for the press, the key or the command that did so,
  so that it does not work with a number the user has not seen. New: `onHeld(_:)` hears of it.
- New: `Command(…).takingTyped()` for a command that works with the values of fields, such as an export: what is typed is taken
  before it runs. Without it such a command had the old value until return was pressed.
- Fixed: a text or a number that was typed and not returned was lost when its window closed or the app quit. It is taken before
  `onClose` runs.
- Fixed: a button pressed by its own key worked with the old value of a field that was typed in. What is typed is taken first,
  as by a click on the button.
- Changed: command search finds names by the words of a question, "how do I fade", and lists a name that only holds the typed
  letters somewhere apart after all others, also after the app's own rows.
- New: `onReturn(_:)` on `TextField` runs a block when return is pressed in the field, as to save under the name typed.
- Fixed: `takesDrops`, or another change laid on `Workspaces`, took their tabs and the layout button out of the title bar.
- New: `Input.menu(at:)` tells a custom part of a right click before its menu opens. A `switch` over `Input` needs a `default`.
- New: `Window(compact:)` makes a window small for as long as the app says so, such as on a start page: as wide as asked for,
  and as high as its content, which it follows. Then it goes back to the place and size it had, and only those are remembered.
- New: `Window(kind: .screen)` covers the whole screen, menu bar and Dock too, with nothing but its parts, such as a video.
  Escape closes it, and the keyboard goes back to the window it came from. A `switch` over `Window.Kind` needs the new case.
- New: `App.ran(_:)` tells the app the id of each of its commands that ran.
- New: `Panel(padding:)` sets the room round a panel's parts. With `.space0` the rows of a list go from edge to edge.
- New: `Rank.warning` for an icon or a text, `Text(bold:)`, `Heading(prefix:)` and `Link(rank:)`. A `switch` over `Rank` needs
  the new case.
- New: `NumberField(reads:)` takes another way to write a number, such as a time.
- New: `Row(wraps:)` goes on in the next line where its width ends.
- New: `Form(names:)` sets how wide the names are, so that several forms line up.
- New: `Tabs(style: .row)` for tabs inside a panel: a boxed row without an arrow and without a second padding.
- New: `Panel(hidden:)` for a panel of a workspace that starts hidden, until the layout menu or the `front` of its tabs brings it.
- Fixed: a stack of tabs is never so narrow that the tab in front shows no letter of its name.
- New: `Panel(shown:)` is false while a panel of a workspace is hidden, and an app hides the panel or brings it back with it.
- New: `Panel(leading:)` puts parts after the title and its count or note. `actions` stay at the end of the bar.
- New: `SearchField(short:)` for a title bar: an icon that opens to the field when it gets the keyboard.
- New: `unlabelled()` on `TextField`, `NumberField`, `Select` and `ColorField`: the label is spoken and not drawn, for a row that
  has its name already.
- New: `Button.short(_:)`: in a row with too little room the button leaves out its key, and then shows a shorter word.
- New: `Button(command:running:stop:)`: a command's button that becomes "stop" while the command's work runs.
- New: `Switch(command:)`: a switch with the name, the state, the key and the hint of a command that toggles.
- New: `spoken(_:)` on `TextField` and `NumberField`: a screen reader hears this name in place of a short label.
- New: ten icons for the tools of an editor: `select`, `split`, `roll`, `slip`, `slide`, `ripple`, `rateStretch`, `zoomIn`,
  `trimStart` and `trimEnd`.
- New: `App.menuBar` with `BarMenu`: an app with many groups of commands arranges them in a few menus, the everyday commands as
  lines and the others in submenus. Without it each group has a menu of its own, as before.
- Fixed: after a click on a panel's title, its arrow or a tab, space, return, left and right are for the commands of that panel.
  They folded the panel or changed the tab. Reached with the tab key the title and the tabs keep them.
- Fixed: parts that go, as in a `Switcher` or a list that gets shorter, leave nothing of themselves on the screen, and one that
  comes back to its old place is drawn.
- Fixed: the focus ring of a part beside a scrolled area, such as the line between two areas, is whole.
- Fixed: the focus ring of a custom part leaves no line behind when it moves with a change that names an area of the part.
- New: the test driver's `stale` compares the screen with the window drawn anew, and `shot` shows what is on the screen.
- Changed: plain text in JetBrains Mono is drawn in the medium weight in dark themes, so it reads as strong there as in light ones.
- New: `App.textScale` names the text size the app calls 100%. The user's four steps go from there.
- New: a theme's own sizes that begin with `app.size.` grow with the text, as Mullion's `size.` ones do.
- New: `Area(hugs:)` makes an area of a split no longer than its parts want, until the user moves a line of it.
- Changed: a note after a panel's title that has too little room loses its last parts, joined with " · ", before its letters.
- New: `.smallest`, `.largest` and the `smallest` of an `Area` also take a token, which follows the theme and the text size.
- Fixed: a size that grows with the text is a whole number of points, rounded up. A select could cut its longest name by a
  tenth of a point.
- New: `.shape(_:)` keeps a part, such as a viewer, in the ratio of two sides: as wide as its room and as tall as that makes it.
- Fixed: the line between two areas of a split lies on whole pixels. It could be drawn soft over three of them.
- Fixed: where a scrolled area gets smaller and begins to scroll, nothing of its content stays below its new end.
- Changed: a part with `.width(.fill)` among a panel's actions gives way to the title or the tabs, down to its least width.
- New: `Window(padded: false)`: the content reaches from the title bar to the status line and from side to side.
- New: a press of the key of a command that is off says its name and its `offHint` in the status line's `Hint()`.
- Changed: the theme picker's selects for the day and the night theme say why they are off while the app wears one theme.
- New: rows of a list with `dragsOut: true` and no moves can be dropped on what another row of the same list holds, such as a
  folder.
- Fixed: an area that hugs left empty room in a window, since the most its parts want on the widest screen counted too.
- New: the driver's `--text-scale` starts an app with another text size as its 100%.
- Changed: "hide names" of a tool strip is its words alone, without a dash before them.
- New: `resets(_:)` on `NumberField` and `TextField`: a double click on the field's name puts back its default.
- New: `ToolStrip(hasNamesItem:)`: a second strip over the same `selected` and `showsNames` leaves out "hide names".
- Changed: a `.bare` button that is given its width shows its key at its end, as a line of a menu does.
- Changed: in a window with too little room, the area of the panel that was asked for last folds after the others. A panel's
  `folded` is true, and the `front` of its tabs empty, while its area has no room: set them, and the panel shows.
- New: `Command.hint(_:)` takes a block that says what the command would do now, asked as one of its controls is pointed at.
- New: the shortcuts editor counts the commands, those with a key and those the user changed, lists only the changed ones
  with "Show changed", and copies the set in use with "Duplicate".
- New: `TextField(onStep:)` for a value written in words: the arrow keys step it, and a click selects all of it.
- New: `leavesOnReturn()`: return in a field inside the part gives the keyboard back to the part that had it before.
- New: `.menu { ... }` asks for a part's menu each time it opens.
- New: `CustomPart.keyBox(in:_:)`: a part with thousands of items gives the box of the focus ring without making them.
- New: `Button(running:stopHint:)`: what a press does while the button reads "stop". The hint of the start is not told then.
- Changed: tab and shift-tab reach a custom part's `take` first. A part that returns true for every key now keeps tab: return
  false for the keys it does not use.
- Changed: the tooltip of an item of a custom part stands at that item. It stood beside the whole part.
- Changed: the names in a bar of tabs keep their places whatever is in front, and only the width of the bar says how many show.
  A long note no longer takes the room of a name.
- Fixed: the key of a workspace with ⌥ held, such as ⌥⇧5, wrote a sign into the text field with the keyboard. It opens the
  workspace, and the text is taken.
- Fixed: `Painter.path` takes the ink of a selected row, as lines, texts and icons do.
- New: `Workspaces(swipes:)`: while it reads false, a swipe on the title bar brings no other workspace.
- Changed: the layout menu says of a panel that floats that it is "in its own window", and choosing it brings that window to the
  front. It hid it before.
- Changed: a press on a button or a toggle button leaves the keyboard where it was in the same panel. What was typed there is
  taken first. In another panel, and on a button that opens a menu or can be stopped, the press takes the keyboard as before.
- Fixed: a `hint` written after `labelled()` reaches the control: the status line shows it for the keyboard, and a screen reader
  has it as the control's help.
- Fixed: a custom part whose `ReaderItem` has no name, no value and no items was told as a group without a name. It is not told.
- Fixed: a screen reader's press gives the keyboard to the same part as the pointer's press, so a button whose command belongs
  to its panel works from every panel.
- Changed: a `Select` with `.width(.fill)` can be narrower than its longest option, which is then cut. With its label beside it,
  it fills where the line of the two was given a width.
- Changed: the names of a form are muted, and so is the name that `labelled(above: true)` draws.
- Changed: the texts of an `EmptyState` wrap. They were cut. Its dashes are shorter.
- Changed: the next step of a `Message` stands under the text where that makes the message lower.
- Changed: a menu that `opensMenu(when:)` opened closes for a letter or a digit that starts none of its names, and the part with
  the keyboard gets it.
- Changed: the tabs of a panel that have no room are in a menu after the others. They were cut to a few letters.
- Changed: workspace tabs have lines between them and are as tall as the title bar, the layout button has an outline, and the knob
  of a slider is in ink.
- Changed: a new line of the app shows in the status line at once, whatever the pointer rests on, until the pointer moves or
  tab goes on.
- Changed: a list, a table and a tree have no focus ring while a filled selected row shows, except with "more contrast".
- Changed: a button shows its key as "esc" or "return" where it is one of these two alone.
- Changed: the space key is written "space" wherever a key is shown. Its sign could not be told from a line.
- Changed: the parts of a panel's `actions` stand `space.4` apart. They stood `space.2` apart.
- Changed: a folded panel with a note no longer says "folded", and outside `Workspaces` has no line under it.
- Fixed: a panel that was folded when the app quit was narrower in the next run. Its open width is in the settings file.
- Fixed: a custom part with the keyboard was asked for its items with every layer that was drawn. It is asked once after a change.
- Fixed: the focus ring of a list that goes from wall to wall was cut off. It stands just inside the edge.
- Fixed: the focus ring of a part at the edge of a scrolled area was cut off. It stands just inside the part's edge there.
- Fixed: a `Message` that says nothing still took a gap in the column it is in.
- Fixed: the line between two areas took the clicks on the edge of a title bar beside it.
- Fixed: parts whose layout turns on the width, as the rows of a named tool strip or a text that wraps, could be left laid out
  for another width after the window asked what its content needs. They are laid out again.
- Fixed: a row can be dragged with command held. The selection changes when the button is let go, not when it goes down.
- New: every control of the theme picker and the shortcuts editor has a hint, and the rows of both have a menu: use a theme by
  day or by night, change or reset the key of a command.
- New: `Theme.width(of:)` measures a text before it is drawn, for a custom part that is as wide as its words.
- Fixed: a panel whose area had folded for want of room opens when the layout menu or the app asks for it.
- Fixed: the shortcuts editor cuts the name of a command last. Its other columns give the name what they do not need, and the
  empty one of the clashes all of its room. That one is back with the first clash, also where it begins on the open page.
- New: `takesReturn(_:)` on every `Button`. With false, return in a field elsewhere in the window does not press this main button.
- Fixed: over a row of a menu the status line says the command's hint, or its `offHint` while it is off. It said nothing there. A
  screen reader hears the same line as the row's help.
- New: `Mover(_:redraws:box:draw:)` draws the mover again with its value, and not the part under it: for a number or a graph that
  changes a few times a second.
- Fixed: a key given in the shortcuts editor makes only the rows it changes anew. Over 2,000 commands that takes 3.3 ms, not 5.6.
- New: `TextField.resting(_:)` shows a shorter text while the field is not typed in, as "28.7 px" for "28.667 px".
- Changed: `Tabs(style: .row)` has a gap and a line under the row. What scrolled under it was cut at the buttons.
- Fixed: a tab that comes to the front builds its own stack anew and no longer the whole workspace. A press in the panel beside it
  goes on, so that a row can be dragged with the press that brought the tab forward.
- Fixed: up and down step the number at the end of a slider while it is typed, by ten steps with shift. They did nothing there.
- Fixed: a low scrolled area that gets another size, as when a tab beside it comes to the front, leaves nothing old. Letters of
  its rows could be missing, or stay where the area no longer was.
- Fixed: the titles of a table move with its columns where the table itself keeps its size. They were left where they stood.
- Fixed: with the pointer on the name beside a field, the hint says the name too, as it does on the field.
- Fixed: tabs of a stack that share one `folded` ask for nothing while the first of them is told that it is open.
- Fixed: an area with `hugs` keeps no empty room when its window is made narrower.
- Fixed: a picture of the window has no hole where a hosted view is see-through: the window's ground shows there.
- New: `App.lookIsChanged` tells the app whether the user chose another theme, text size or contrast, and puts the first look back.
- Changed: the rows of a `ToolStrip` that runs down are as wide as the strip. With `.width(.fill)` the fill of the active tool
  ended where the longest name did.
- Changed: a count or a note of a panel that would be cut to fewer than six letters is not drawn, and the title's tooltip has
  it. A front tab with room for fewer than three letters of its name stands without it.
- Changed: a `SearchField(short: true)` in a panel's bar with hardly any free room opens over the title or the tabs. It stayed as
  narrow as its icon.
- New: `Hint(_:name:)` puts a bold word before the app's own line in the status line.
- New: `Command(listed: false)` keeps a command out of the menu bar, command search and the shortcuts editor. It runs as ever.
- Fixed: a panel whose area folded for want of room is "folded" in the layout menu, and choosing it brings it. It had a tick,
  and choosing it hid the panel.
- Fixed: a window without a width, such as that of a panel taken out, has the height that a part with `.shape` needs.
- New: `Command.menuName(_:)`: a command's line in the menu bar reads what the command would do now, such as "undo delete".
- New: `App.tooltips` lets an app's user turn tooltips off. The hint and what is spoken stay.
- Changed: after the first tooltip the next ones show at once while the pointer moves along a row of controls.
- Fixed: a list that gets lower keeps its chosen row in sight.
- Fixed: after the app brought a panel forward, showed one or hid one, space folded the panel with the keyboard. Its keys now
  go on to the commands, as after a click on a title.
- Fixed: the test driver's `stale` told of slanted lines that were drawn again in several pieces at once, as if something old
  stood there.
- Changed: a layout takes less time. The words of the app's table are looked up once, and the screen is asked for its room
  once in a layout.

## 0.6.0

- New: `Workspace(page:)`, a page among the workspaces that shows any parts, without panels and without a tab.
- New: `Workspaces(when:)`. While it reads false the title bar has no workspace tabs and no layout button, and their commands
  are off.
- New: `Window(titleCommand:)`. A press on the window's title runs a command.
- New: `Button(command:takesReturn:)`. With false, a main button leaves return to another command.
- New: `dragged:` on a slider and a number field tells the app when a drag starts and ends, to make one step of undo of it.
- New: `onMove:` on a list, a table and a tree hands a move of rows to the app, which makes the change itself.
- New: `Part.onScreen` tells the app when a part comes on screen and when it goes off.
- New: `Hosted(wears:)` hands a hosted view the theme and its changes, and `Theme.font` gives the theme's faces.
- New: the title of a panel can follow a value. A long one is cut, and pushes no other panel away.
- Changed: escape while a slider is dragged puts back the number from before.
- Changed: the unit of a number field is shown as it is written. A theme with small letters showed "dB" as "db". It may be
  typed in any letters.
- Changed: a command of the panel that has the keyboard goes before a button with the same key in another panel.
- Fixed: in the system's frame, the content lay over the title bar: the window's three buttons were hidden and took no press.
- Fixed: a row that the app selects no longer scrolls the areas around its list, unless the keyboard is in the list.
- Fixed: the keyboard was left on a part of a workspace that had gone.

## 0.5.0

- New: `Form`, a column of fields whose names line up.
- New: `labelled()` on a select, a colour field and a text area.
- New: `align:` on a number field and a text field puts the text at the end of its box, at rest and while it is typed in.
- New: `ToggleButton(icon:name:on:)` and `ToggleButton(icon:command:)` show an icon alone. The icon `loop` came to the set.
- New: the name of a button with a menu can follow a value.
- New: a list and a scrolled area scroll while something dragged rests at their edge.
- New: something can be dragged out of a `Hosted` view, with `lifts:`.
- New: a custom part is told where the pointer is over it and that it left (`CustomPart.pointerMoved`).
- Changed: the value of `Tabs(front:)` is empty while the stack is folded. Setting it opens the stack also for the tab that was
  in front.
- Fixed: a list with `typeToJump` kept keys it has no use for from the commands: those with ⌥, delete, and space at rest.

## 0.4.0

- New: `labelled()` on a text field and a number field draws the label before the box and not over it, as in a panel's title
  bar.
- Fixed: a custom part in a row of a list, a tree or a table took every press, also one it had no use for. Such a press is
  now one on the row: it selects, opens, and starts to drag the row.

## 0.3.0

- New: `Switcher` shows other parts for each state of a value, and none of another state is built. With nothing to show it
  takes no room and leaves no gap.
- New: `Tabs(front:)` names the tab in front with a value: set it to bring a tab to the front.
- New: `Part.opensMenu(when:)` opens the menu of a button, a select or a part from a command.
- Fixed: a panel that floats out of tabs inside another part closes when that part goes. It was there twice when the part
  came back.
- Fixed: a tab that changed in `Tabs` inside a panel made the app forget which workspace showed at its last end.
- Fixed: `takesKeyboard(when:)` in a floating panel gives its window the keyboard. With the same part in two windows only
  one takes it: the one that has the keyboard, if it asks too.

## 0.2.0

- New: any part takes what is dragged onto it, with `Part.takesDrops(hint:drop:)`: rows, something out of a custom part,
  and files from the Finder.
- New: a custom part says at each move what a drop would do and where (`CustomPart.dropHint`, `dropLeft`, `drop`), and
  lets something be dragged out of it (`lifts`). The types are `Dragged` and `Drop`.
- New: `dragsOut: true` lets the rows of a list or a table be dragged out where they cannot be moved.
- New: a drag that starts on one of several selected rows takes them all.
- New: a custom part is told of a drag again when the held keys change while the pointer rests.
- New: `Button(icon:name:)` shows an icon alone; its name and key are in the tooltip and are spoken. The same with
  `command:` or `menu:`. Two icons for it: `stepBack` and `stepForward`.
- New: `Button(command:label:)` shows a shorter word in place of the command's name and keeps its key.
- New: the name of a button can follow a value.
- New: `Part.onChange(of:_:)` runs work when a value changes.
- New: `Part.takesKeyboard(when:)` puts the keyboard into a part, as into the first field of a form.
- New: a number field and a colour field tell the app that they show something they do not take, with `refused:`.
- New: a stack of tabs has the fold arrow of a panel, and folds as one.
- Fixed: tabs shrink to the room they have, where they pushed the panels beside them away.
- Fixed: a long text, or a long note, is cut in its panel and no longer widens it.
- Fixed: a panel that is folded beside others keeps its width.
- Fixed: a text that wraps kept the lines of another width where its area got more or less room than its share, and
  held the line of a split beside it back.
- Fixed: a field that is off shows no problem.
- Fixed: the button at the end of a colour field is spoken with the name of its field.
- Fixed: a part that lies over a `Hosted` view gets the press.
- Changed: what a drop changes is one step of undo, also for `EmptyState.takesRows`.
- Fixed: the note of a panel that is cut has its full text in its tooltip.
- New: the test driver's `files` command drags files in.

## 0.1.5

- Fixed: a click in a list, a tree or a table that was scrolled away from its selected row, and did not have the
  keyboard yet, selected another row than the one under the pointer. A press now scrolls nothing before its row is
  known, and a button cut by the edge of a scrolled area stays under the pointer while it is pressed.

## 0.1.4

- Fixed: the focus ring of a field with a problem was drawn over the message under it. The message now stands below
  the ring, and such a field is taller by that room.

## 0.1.3

- The readme is shorter: what Mullion is, a quick start, one example and links. The five ideas, the help for a build
  that fails and the demo's pages have moved to `docs/starting.md`, which is now a step by step.
- Every page in `docs/` is shorter and in plainer words.
- `SPEC.md` is a short explanation of the kit with diagrams. The longer one stays in version 0.1.2.
- No code has changed.

## 0.1.2

- The readme gives the address of the repository. No code has changed.

## 0.1.1

- Fixed: in a theme whose bold letters are wider than its plain ones, the text of a selected row of a list, a tree
  or a table was cut at its old width. Such a row now has the room from the start. The bundled themes were not
  touched by it: their letters are all of one width.
- Fixed: return on a number or a colour that the field refuses no longer presses the main button, which went to work
  with the old one.
- Fixed: a row that the app selects is brought into view in a list, a tree and a table.
- Fixed: a meter's number longer than those at the ends of its range lost its last digits.
- Fixed: the theme picker cut its last row in a theme whose `size.target` is larger than its `size.row`.
- Seven more samples, ten in all: `timer`, `recipes`, `budget`, `palette`, `console`, `trip` and `habits`. They and
  `panels` each have a look of their own.
- `Samples/README.md` shows every sample with its picture.
- The README is shorter and in plainer words.
- Known: a value that changes outside a command is no step of undo, so an older step that is undone puts back what
  the value held then, and the newer change is lost. Give such a value `undo: false`, as `habits` does.
- Known: an app is not told that a field holds a number or a colour it refuses.
- Known: the button at the end of every colour field has the one spoken name "Theme colours".
- Known: the token `radius` is read from a theme and checked, but no part draws with it yet. Corners are square
  whatever it says.

## 0.1.0

The first version. It follows spec version 1.0, draft, 2026-12-22, on macOS 27. The section numbers are those of
`SPEC.md`.

- **App and windows (4):** the app, main and tool windows, further windows, the title bar with a note and the
  app's own parts, the status line, the menu bar made from commands, and settings kept between runs in one
  readable file. Both window frames: the system's, and the `drawn` one with square corners and three square
  buttons.
- **Layout (5):** column, row, grid, split, stack, scroll, spacer and rule; hug, fill and fixed sizes, a smallest
  and a largest size, padding from the space scale; text that wraps; right-to-left windows.
- **Values (6):** `Value`, `ListValue`, derived values, and undo built in for what a command changes.
- **Commands and keys (7):** one command for its button, menu line, command search row, shortcuts editor row and
  hint; the standard commands; shortcut sets with their clash report; the keys macOS keeps are refused; commands
  of one panel.
- **Panels and workspaces (8):** panels that fold, move, stack as tabs, float and hide; workspaces in the title
  bar; the layout menu, kept arrangements, each with a command, and a reset that can be undone.
- **Tokens and themes (9):** `tokens.json`, four themes (`dark`, `light` and their pairs of more contrast), an
  app's own tokens and theme files, contrast checks when a theme loads, four text sizes.
- **Text (10):** one strings table, lowercase labels from a token, text the user typed never changed, two faces,
  digits of one width, the cut with "…" and its full text in the tooltip. The JetBrains Mono font is inside.
- **Controls (`CONTROLS.md`):** text, heading, key chip, icon, picture and rule; buttons, toggle buttons, the
  tool strip and links; tick box, choice, switch, select and menu; text field, text area, number field, search
  field, key field and colour field; slider, progress and meter; list, tree and table, tested with 100,000 rows;
  command search, the shortcuts editor and the theme picker.
- **Your own part (11):** `CustomPart` with its painter, input, trackpad gestures and screen reader items;
  movers on layers of their own; hosted system views.
- **Blocks (12):** parts drawn into a pixel buffer or a Metal texture, on any thread, with their own theme and
  scale, the background clear on request.
- **Accessibility (13):** role, name, value, keys, a visible focus ring and a click area of at least `size.target` in every control;
  reduce motion; no state shown by colour alone.
- **Messages (14):** the hint, inline messages, empty states, tooltips and dialogs. There are no toasts.
- **Resources (15):** a budget for every part, held by its test; nothing drawn and no timer while idle, but for
  the blink of a text cursor; only the rows in view are made.
- **Files (16):** the settings, theme, tokens and shortcut files and pictures are read as hostile input.
- **The test driver (23),** in debug builds only: clicks, keys, typing, scrolls, gestures, pictures and the
  accessibility tree, from a pipe.
- **The demo app and three sample apps:** `swift run demo` shows every control in every state and theme;
  `Samples/` holds `hello`, `tasks` and `panels`.

Not in this version: drag and drop between apps, printing, and a date picker. Not tried: real VoiceOver, a real
trackpad, keyboard layouts other than the US one, and a drawn frame moved, resized at its edges and tiled under a
real pointer (`SPEC.md` sections 4 and 21).

Known:

- The theme picker can show one theme two ways: as its own row ("dark-contrast"), or as the row of its pair
  ("dark") with "more contrast" on, by the way it was chosen.
- A text area that has the keyboard shows its focus ring but no text cursor while its window is not the active
  one. Text fields and search fields do show one. Not yet seen in an active window.
- A slider's number too wide for its room scrolls its first digits out of sight while it is typed ("12.25" shows
  as "2.25" in the `panels` sample).
- A number field without a unit cannot be dragged while it is being typed in.
- In a field with a problem that has the keyboard, the focus ring covers the top edge of the problem mark.
- In a right-to-left window a line of a text area without a letter, "-5", is turned round while the area is typed in.
  One-line fields keep it as it is drawn.
- In a one-line field whose text is wider than it and reads the other way than its window (a number or Latin letters in
  a right-to-left window, Hebrew in a left-to-right one), a letter typed at the start is not seen: the line moves on by
  it. The text and the cursor are right. There an undo or a redo with the cursor at the start, or a Hebrew letter typed
  inside a number, can leave the cursor out of view until the next key.
- In a one-line field each typed letter costs more the longer the text: about half a millisecond in a short one, 1.7 ms
  at 1,000 letters, in an optimised build. Past some 1,200 letters the 2 ms of the spec are not held. A text area does
  not grow so: it lays out only what it shows.
- In a one-line field that holds thousands of letters of a language that is read from the right, each typed letter
  takes a moment to show: about half a second at 6,000 letters, most of it in the system's own text layout.
- The first block of a program that has shown no window also reads the fonts: 15 ms on the main thread in an optimised
  build, for a block of 1920 by 1080 pixels with ten lines of text. Make it while the program starts. Once a window has
  drawn, the first block takes 0.9 ms.
- A command of a workspace, or of an arrangement kept in one, is listed as able to run in a window that does not
  have that workspace, where it does nothing. Two windows that each hold `Tabs` in no workspace share the commands
  of their kept arrangements: those of the one changed last.
- The text of the field that is being typed in shows through a long tooltip that lies over that field.
- A line of text of some 5,000 letters or more (32,768 points) is not drawn in a font of the app's own or the
  system's, such as Arial. In JetBrains Mono, which the kit brings, it is.
- "Open the menu for this" on a key an app or a user gave it does nothing in the field of command search.
- An open menu stays open when the user goes to another app. A click in another window of the same app closes it.
- Once a list in a tool window was pressed, a button pressed there leaves the keyboard with that window.
