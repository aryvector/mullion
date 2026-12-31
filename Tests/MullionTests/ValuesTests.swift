import Foundation
import Testing

@testable import Mullion

// SPEC section 6, "Values". "Read and write on the main thread only" is held by the compiler: every type here is
// of the main actor, so a use from another thread does not build. "No loops": a derived reading is made from
// readings that exist already and its source is fixed, so none can be written that depends on itself.
// "Changes are gathered" and "only watchers redraw" are tested where they show, on a surface (`PartsTests`).

@MainActor @Suite struct Values {
    @Test func aChangeTellsWhoWatchesAndTheSameValueAgainTellsNobody() {
        let name = Value("a")
        var told = 0
        let watch = name.watch { told += 1 }
        name.value = "b"
        #expect(told == 1 && name.value == "b")
        name.value = "b"
        #expect(told == 1, "setting the same value again does nothing: no event")
        withExtendedLifetime(watch) {}
    }

    @Test func aWatchThatIsLetGoOfHearsNoMore() {
        let name = Value(0)
        var told = 0
        var watch: Watch? = name.watch { told += 1 }
        #expect(name.watcherCount == 1)
        watch = nil
        name.value = 1
        #expect(told == 0 && name.watcherCount == 0 && watch == nil)
    }

    @Test func aDerivedReadingFollowsItsSourceAndTellsOnlyWhenItsResultDiffers() {
        let selected = Value<Int?>(nil)
        let canRemove = selected.map { $0 != nil }
        var told = 0
        let watch = canRemove.watch { told += 1 }
        #expect(canRemove.value == false)
        selected.value = 2
        #expect(canRemove.value == true && told == 1)
        selected.value = 5
        #expect(canRemove.value == true && told == 1, "the result is the same: no event")
        selected.value = nil
        #expect(canRemove.value == false && told == 2)
        withExtendedLifetime(watch) {}
    }

    @Test func aReadingDerivedFromADerivedOneFollowsToo() {
        let width = Value(3)
        let label = width.map { $0 * 2 }.map { "\($0) points" }
        #expect(label.value == "6 points")
        width.value = 4
        #expect(label.value == "8 points", "the reading in between is kept alive by the one made from it")
    }

    @Test func aDerivedReadingThatIsLetGoOfWatchesItsSourceNoMore() {
        let source = Value(1)
        var derived: Reading<Int>? = source.map { $0 + 1 }
        #expect(source.watcherCount == 1)
        derived = nil
        #expect(source.watcherCount == 0 && derived == nil)
    }

    @Test func aListReportsWhatChangedByRow() {
        let tasks = ListValue(["a", "b", "c"])
        var seen: [ListValue<String>.Change] = []
        let watch = tasks.watch { seen.append($0) }
        tasks.append("d")
        tasks.insert("x", at: 1)
        tasks.remove(at: 0)
        tasks.replace(at: 0, with: "y")
        tasks.set(["only"])
        #expect(seen == [.added(3..<4), .added(1..<2), .removed(0..<1), .replaced(0), .all])
        #expect(tasks.rows == ["only"])
        withExtendedLifetime(watch) {}
    }

    // SPEC 15: "A row moved by its key in a list, tree or table of 100,000 rows | … | 4 ms, the slowest 8.3
    // ms". Rows that move tell which of them went where. The list is not set anew for it, so what shows it has
    // no need to look at any other row.
    @Test func aMoveTellsWhichRowsWentWhereAndTheOthersKeepTheirOrder() {
        let tasks = ListValue(["a", "b", "c", "d", "e"])
        var seen: [ListValue<String>.Change] = []
        let watch = tasks.watch { seen.append($0) }
        #expect(tasks.move(IndexSet([1, 3]), toGap: 5) == IndexSet(3...4))
        #expect(tasks.rows == ["a", "c", "e", "b", "d"] && seen == [.moved(IndexSet([1, 3]), to: 3)])
        let went = (0..<5).map { ListValue<String>.Change.place($0, after: IndexSet([1, 3]), to: 3) }
        #expect(went == [0, 3, 1, 4, 2])
        #expect(tasks.move(IndexSet(integer: 4), toGap: 0) == IndexSet(integer: 0))
        #expect(tasks.rows == ["d", "a", "c", "e", "b"] && seen.last == .moved(IndexSet(integer: 4), to: 0))
        // Rows that stand there already, and a place that holds no row, change nothing and tell nothing.
        #expect(tasks.move(IndexSet(integer: 0), toGap: 1) == nil && tasks.move(IndexSet(integer: 9), toGap: 0) == nil)
        #expect(tasks.move(IndexSet(integer: 0), toGap: 9) == nil && seen.count == 2)
        withExtendedLifetime(watch) {}
    }

    @Test func aListsCountIsAReadingThatFollowsIt() {
        let tasks = ListValue(["a"])
        var told = 0
        let watch = tasks.count.watch { told += 1 }
        tasks.append("b")
        #expect(tasks.count.value == 2 && told == 1)
        tasks.replace(at: 0, with: "z")
        #expect(told == 1, "the count is the same: no event")
        withExtendedLifetime(watch) {}
    }

    @Test func aRowThatIsNotThereAndTheSameRowsAgainChangeNothing() {
        let tasks = ListValue(["a", "b"])
        var told = 0
        let watch = tasks.watch { _ in told += 1 }
        tasks.remove(at: 2)
        tasks.remove(at: -1)
        tasks.insert("x", at: 3)
        tasks.replace(at: 9, with: "x")
        tasks.replace(at: 0, with: "a")
        tasks.set(["a", "b"])
        #expect(told == 0 && tasks.rows == ["a", "b"])
        withExtendedLifetime(watch) {}
    }
}

// docs/values.md, "The row that is chosen".

@MainActor @Suite struct RowAtAPlace {
    @Test func itFollowsThePlaceAndTheList() {
        let (jars, picked) = (ListValue(["rice", "oats"]), Value<Int?>(nil))
        let row = jars.row(at: picked)
        var told: [String?] = []
        let watch = row.watch { told.append(row.value) }
        #expect(row.value == nil)
        picked.value = 0
        jars.replace(at: 0, with: "brown rice")
        jars.replace(at: 1, with: "rolled oats")
        jars.append("salt")
        #expect(told == ["rice", "brown rice"], "a change of another row is not told")
        picked.value = 7
        #expect(row.value == nil, "no row is there")
        jars.set([])
        picked.value = 0
        #expect(row.value == nil && told == ["rice", "brown rice", nil])
        withExtendedLifetime(watch) {}
    }

    @Test func itKeepsWhatItFollowsAndIsKeptByNeither() {
        let picked = Value<Int?>(0)
        weak var list: ListValue<String>?
        weak var gone: Reading<String?>?
        do {
            var row: Reading<String?>?
            do {
                let jars = ListValue(["rice"])
                list = jars
                row = jars.row(at: picked)
            }
            gone = row
            #expect(list != nil && picked.watcherCount == 1)
            list?.replace(at: 0, with: "oats")
            #expect(row?.value == "oats")
            row = nil
        }
        #expect(gone == nil && list == nil && picked.watcherCount == 0)
    }
}

// SPEC section 6, "Undo".

@MainActor @Suite struct UndoHistory {
    @Test func whatACommandChangesIsOneStepNamedAfterIt() {
        let history = History(.builtIn)
        let (draft, tasks) = (Value("milk"), ListValue(["bread"]))
        history.run("add task") {
            tasks.append(draft.value)
            draft.value = ""
        }
        #expect(history.count == 1 && history.undoName == "add task")
        #expect(history.undo())
        #expect(draft.value == "milk" && tasks.rows == ["bread"], "undo puts the old values back")
        #expect(history.redoName == "add task" && history.redo())
        #expect(draft.value == "" && tasks.rows == ["bread", "milk"], "redo applies them again")
        #expect(!history.redo(), "nothing is left to apply again")
    }

    @Test func aValueChangedTwiceInOneCommandGoesBackToWhatItHeldBefore() {
        let history = History(.builtIn)
        let count = Value(1)
        history.run("count") {
            count.value = 2
            count.value = 3
        }
        history.undo()
        #expect(count.value == 1)
        history.redo()
        #expect(count.value == 3)
    }

    @Test func aChangeOutsideACommandIsNoStep() {
        let history = History(.builtIn)
        let text = Value("")
        text.value = "typed"
        #expect(history.count == 0 && !history.undo() && text.value == "typed")
    }

    @Test func aCommandThatChangesNoValueLeavesNoStep() {
        let history = History(.builtIn)
        let text = Value("same")
        history.run("nothing") { text.value = "same" }
        history.run("there and back") {
            text.value = "other"
            text.value = "same"
        }
        #expect(history.count == 0)
    }

    @Test func aValueKeptOutOfUndoIsNotPutBack() {
        let history = History(.builtIn)
        let (search, kept) = (Value("", undo: false), ListValue<Int>([], undo: false))
        let name = Value("a")
        history.run("rename") {
            search.value = "find"
            kept.append(1)
            name.value = "b"
        }
        history.undo()
        #expect(name.value == "a" && search.value == "find" && kept.rows == [1])
    }

    @Test func theHistoryKeeps200StepsAndDropsTheOldestFirst() {
        let history = History(.builtIn)
        let count = Value(0)
        for step in 1...205 { history.run("step \(step)") { count.value = step } }
        #expect(history.count == 200)
        var undone = 0
        while history.undo() { undone += 1 }
        #expect(undone == 200 && count.value == 5, "the five oldest steps are gone")
    }

    @Test func anAppCanSetAnotherLength() {
        let history = History(.builtIn(steps: 2))
        let count = Value(0)
        for step in 1...3 { history.run("step") { count.value = step } }
        #expect(history.count == 2)
        #expect(Undo.builtIn(steps: 0) == Undo.builtIn(steps: 1), "a history holds one step at least")
    }

    @Test func anAppWithItsOwnHistoryIsNotRecorded() {
        let history = History(.own)
        let name = Value("a")
        history.run("rename") { name.value = "b" }
        #expect(name.value == "b" && history.count == 0 && !history.undo())
    }

    @Test func aNewStepAfterAnUndoEndsWhatCouldBeAppliedAgain() {
        let history = History(.builtIn)
        let name = Value("a")
        history.run("one") { name.value = "b" }
        history.undo()
        history.run("two") { name.value = "c" }
        #expect(!history.redo() && history.undoName == "two" && name.value == "c")
    }

    // docs/values.md: "redo brings back what stood there": a change outside a command is in no step, and is not lost by one.
    @Test func redoBringsBackAChangeThatWasMadeOutsideACommand() {
        let history = History(.builtIn)
        let (rows, name) = (ListValue(["a"]), Value("one"))
        history.run("add") {
            rows.append("b")
            name.value = "two"
        }
        rows.append("c")
        history.undo()
        #expect(rows.rows == ["a"] && name.value == "one")
        // The other way round too: what was changed while the step was undone is there again after the next undo.
        name.value = "three"
        history.redo()
        #expect(rows.rows == ["a", "b", "c"] && name.value == "two")
        history.undo()
        #expect(rows.rows == ["a"] && name.value == "three")
    }

    // What works something out from one value of a step may read another one of it: both hold what belongs together by then.
    @Test func aWatcherReadsNoStepThatIsHalfPutBack() {
        let history = History(.builtIn)
        let (jars, picked) = (ListValue(["rice", "oats"]), Value<Int?>(1))
        let name = picked.map { place in place.map { jars.rows[$0] } ?? "none" }
        let share = picked.map { "\(($0 ?? -1) + 1) of \(jars.count.value)" }
        history.run("remove") {
            jars.remove(at: 1)
            picked.value = nil
        }
        #expect(name.value == "none" && share.value == "0 of 1")
        history.undo()
        #expect(name.value == "oats" && share.value == "2 of 2")
        history.redo()
        #expect(name.value == "none" && share.value == "0 of 1")
        history.run("add") {
            picked.value = 0
            jars.append("salt")
            picked.value = 1
        }
        history.undo()
        history.redo()
        #expect(name.value == "salt" && share.value == "2 of 2")
    }

    @Test func theCountIsToldOnceAndOnlyWhereItChanged() {
        let history = History(.builtIn)
        let rows = ListValue(["a"])
        var told: [Int] = []
        let watch = rows.count.watch { told.append(rows.count.value) }
        history.run("add") { rows.append("b") }
        history.run("rename") { rows.replace(at: 0, with: "c") }
        history.undo()
        #expect(told == [2])
        history.undo()
        #expect(told == [2, 1] && rows.rows == ["a"])
        withExtendedLifetime(watch) {}
    }

    // An app may set one value whenever another changes. What the step itself held counts, not what is worked out anew.
    @Test func aValueSetByAWatcherEndsAsTheStepHeldIt() {
        let history = History(.builtIn)
        let (size, note) = (Value(1), Value("mine"))
        let watch = size.watch { note.value = "size \(size.value)" }
        history.run("grow") { size.value = 2 }
        #expect(note.value == "size 2")
        history.undo()
        #expect(size.value == 1 && note.value == "mine")
        history.redo()
        #expect(size.value == 2 && note.value == "size 2")
        withExtendedLifetime(watch) {}
    }

    // The same where the command set the value itself after the watcher had: whatever the order in which they are put back.
    @Test func whatACommandSetAfterAWatcherIsThereAgainAfterUndoAndRedo() {
        let history = History(.builtIn)
        let (size, note, rows) = (Value(1), Value("mine"), ListValue(["a"]))
        let watch = size.watch {
            note.value = "size \(size.value)"
            rows.set(["row of \(size.value)"])
        }
        history.run("grow") {
            note.value = "draft"
            size.value = 2
            note.value = "own words"
            rows.append("b")
        }
        for _ in 0..<2 {
            #expect(size.value == 2 && note.value == "own words" && rows.rows == ["row of 2", "b"])
            history.undo()
            #expect(size.value == 1 && note.value == "mine" && rows.rows == ["a"] && rows.count.value == 1)
            history.redo()
            #expect(rows.count.value == 2)
        }
        #expect(history.count == 1 && history.redoName == nil, "what the watchers did is no step")
        withExtendedLifetime(watch) {}
    }

    @Test func puttingBackIsNoNewStepAlsoWhenUndoRunsAsACommand() {
        let (history, name) = (History(.builtIn), Value("a"))
        history.run("rename") { name.value = "b" }
        history.run("undo") { history.undo() }
        #expect(name.value == "a" && history.count == 0 && history.redoName == "rename")
    }

    @Test func eachWindowsHistoryIsItsOwn() {
        let (first, second) = (History(.builtIn), History(.builtIn))
        let (a, b) = (Value(1), Value(1))
        first.run("a") { a.value = 2 }
        second.run("b") { b.value = 2 }
        first.undo()
        #expect(a.value == 1 && b.value == 2 && second.count == 1)
    }
}
