# Samples

Ten small apps, each in a style of its own. Each is one short file that uses nothing but Mullion and macOS.

To start one, from the folder of the repository:

```
swift run --package-path Samples/timer
```

Put another sample's name in place of `timer`. Every one of them has a "Settings" window (⌘,), where you can put it in
another theme.

To make one your own, copy its folder out of this repository, then change one line of its `Package.swift`: the
`"../.."` there is the way to Mullion, so write the way from your copy, such as `"../mullion"`.

| | Sample | Style | Look here for |
|---|---|---|---|
| 1 | [hello](#hello) | the bundled themes, here in `dark` | your first window |
| 2 | [tasks](#tasks) | the bundled themes, here in `light` | a list, commands and undo |
| 3 | [panels](#panels) | night blue and orange | workspaces and panels |
| 4 | [timer](#timer) | cream and tomato, round letters | a dial you turn, work that runs by itself |
| 5 | [recipes](#recipes) | old paper, one serif face | a tree beside a text to read |
| 6 | [budget](#budget) | black on white, the most contrast | a table you sort and edit |
| 7 | [palette](#palette) | deep plum and pink | colours, and a part that draws them |
| 8 | [console](#console) | amber on black, square corners | a window frame Mullion draws |
| 9 | [trip](#trip) | white and sea blue, roomy | a form |
| 10 | [habits](#habits) | soft greens, large squares | a grid you tick, by pointer or keys |

`panels`, `timer`, `recipes`, `palette`, `console`, `trip` and `habits` each have a theme of their own. It is the
short text at the top of the file. [Tokens and themes](../docs/tokens-and-themes.md) explains every name in it.

## hello

The smallest app: a field, a button and a status line. Click the field, type a name and press return. [Its
code](hello/Sources/hello/Hello.swift).

<img src="../docs/hello-dark.png" width="360" alt="A dark window with the heading say hello, a field that holds the word world, a lime button greet, and the line hello, world.">

## tasks

A list you add to and take from. "Add task" and "remove" are commands, so each has a key, a hint, a line in the menu
bar, and undo. [Its code](tasks/Sources/tasks/Tasks.swift).

<img src="../docs/samples/tasks.png" width="420" alt="A pale window with a list of three tasks, the first one selected in dark green, and under it a field for a new task beside the button add task.">

## panels

Two workspaces of panels that you can fold, move and float. The bars are drawn by the app and follow the slider. The
frame on the right is a picture made from ordinary parts. [Its code](panels/Sources/panels/Panels.swift).

<img src="../docs/samples/panels.png" width="700" alt="A wide night blue window with two panels: a slider at 50 over eight bars in orange on the left, a frame with a large orange 50 on the right, and the workspace tabs edit and review in the title bar.">

## timer

A kitchen timer. Drag round the dial or use the arrow keys to set the minutes, then press "Start". While it runs, the
main button turns into "Stop"; escape stops it too. [Its code](timer/Sources/timer/KitchenTimer.swift).

<img src="../docs/samples/timer.png" width="340" alt="A cream window with a round dial, 25 of its 60 minutes filled in tomato red and 25:00 in the middle, three buttons for tea, eggs and bread, and a red Start button.">

## recipes

A cookery book. The chapters on the left are a tree. Choose a recipe and read it on the right. [Its
code](recipes/Sources/recipes/Recipes.swift).

<img src="../docs/samples/recipes.png" width="700" alt="A window like an old book page, with soups and breads in a tree on the left and a recipe for leek and potato soup set in a serif face on the right.">

## budget

What a month costs. Click a heading to sort. Double-click a name to change it. The bar at the top follows what you add
and remove. It wears the bundled `light-contrast` theme. [Its code](budget/Sources/budget/Budget.swift).

<img src="../docs/samples/budget.png" width="560" alt="A black and white window with a meter that reads 1237 of 1500, a table of six costs sorted by amount, and a row of fields for a new cost.">

## palette

Five colours side by side. Under each stands its contrast with the window behind it. Type a colour, or choose one.
"Turn round" puts the last one first. [Its code](palette/Sources/palette/Palette.swift).

<img src="../docs/samples/palette.png" width="680" alt="A plum window with five large blocks in red, orange, yellow, green and blue, a contrast number under each, and five colour fields.">

## console

A line you type and its answer, as on an old screen. Click the line, type `help` and press return. The three square
buttons at the top right are drawn by Mullion in place of the system's round ones. [Its
code](console/Sources/console/Console.swift).

<img src="../docs/samples/console.png" width="600" alt="An amber on black window with lines of a console, the last one reading rebma after the command flip amber.">

## trip

A form with a name, sliders, a choice, a tick box, a switch and notes. "Save the plan" writes the plan into a message in the
window. It keeps no file. [Its code](trip/Sources/trip/Trip.swift).

<img src="../docs/samples/trip.png" width="560" alt="A pale blue form titled Plan a trip, with the name Summer by the sea, a place, people and nights, a way to travel, and a note that sums up the plan.">

## habits

A week of habits. Click a square, or walk with the arrow keys and press space. "New week" asks first, since it cannot be
undone. [Its code](habits/Sources/habits/Habits.swift).

<img src="../docs/samples/habits.png" width="454" alt="A pale green window with five habits and seven days, dark green squares with ticks where a habit was done, and a bar at 40 percent.">

## About the pictures

Each app drew its own picture, out of sight, through [the test driver](../docs/test-driver.md). The three round window
buttons belong to the system, so they are missing from the pictures: their place at the left of the title bar is
empty.
