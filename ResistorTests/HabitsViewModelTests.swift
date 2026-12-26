import XCTest
import SwiftData
import UIKit
@testable import Resistor

@MainActor
final class HabitsViewModelTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext!

    override func setUp() async throws {
        container = try TestHelpers.makeModelContainer()
        context = container.mainContext
    }

    override func tearDown() async throws {
        container = nil
        context = nil
    }

    // MARK: - Fetch & Sorting

    func testFetchHabitsSortsActiveBeforeArchived() throws {
        let archived = TestHelpers.makeHabit(name: "Archived", isArchived: true, createdAt: Date.distantPast)
        let active = TestHelpers.makeHabit(name: "Active", isArchived: false, createdAt: Date())
        context.insert(archived)
        context.insert(active)
        try context.save()

        let vm = HabitsViewModel(modelContext: context)

        XCTAssertEqual(vm.habits.count, 2)
        XCTAssertEqual(vm.habits[0].name, "Active")
        XCTAssertEqual(vm.habits[1].name, "Archived")
    }

    func testActiveHabitsFilter() throws {
        let active1 = TestHelpers.makeHabit(name: "Active1")
        let active2 = TestHelpers.makeHabit(name: "Active2")
        let archived = TestHelpers.makeHabit(name: "Archived", isArchived: true)
        context.insert(active1)
        context.insert(active2)
        context.insert(archived)
        try context.save()

        let vm = HabitsViewModel(modelContext: context)

        XCTAssertEqual(vm.activeHabits.count, 2)
        XCTAssertEqual(vm.archivedHabits.count, 1)
    }

    // MARK: - Reordering

    func testMoveHabitsRewritesSortOrderDensely() throws {
        let a = TestHelpers.makeHabit(name: "A", createdAt: Date(timeIntervalSince1970: 100))
        let b = TestHelpers.makeHabit(name: "B", createdAt: Date(timeIntervalSince1970: 200))
        let c = TestHelpers.makeHabit(name: "C", createdAt: Date(timeIntervalSince1970: 300))
        [a, b, c].forEach { context.insert($0) }
        try context.save()

        let vm = HabitsViewModel(modelContext: context)
        XCTAssertEqual(vm.activeHabits.map(\.name), ["A", "B", "C"], "createdAt order before any drag")

        // Drag C to the top.
        vm.moveHabits(from: IndexSet(integer: 2), to: 0)

        XCTAssertEqual(vm.activeHabits.map(\.name), ["C", "A", "B"])
        XCTAssertEqual(vm.activeHabits.map(\.sortOrder), [0, 1, 2], "dense 0..n-1, no ties")
    }

    /// The order must survive a refetch — it's persisted on the model, not a
    /// display-only shuffle held in the view model.
    func testMoveHabitsPersists() throws {
        let a = TestHelpers.makeHabit(name: "A", createdAt: Date(timeIntervalSince1970: 100))
        let b = TestHelpers.makeHabit(name: "B", createdAt: Date(timeIntervalSince1970: 200))
        [a, b].forEach { context.insert($0) }
        try context.save()

        let vm = HabitsViewModel(modelContext: context)
        vm.moveHabits(from: IndexSet(integer: 1), to: 0)

        let refetched = HabitsViewModel(modelContext: context)
        XCTAssertEqual(refetched.activeHabits.map(\.name), ["B", "A"])
    }

    /// A habit added after a reorder lands at the end, not at the top — every
    /// pre-existing habit starts at sortOrder 0, so a new one defaulting to 0
    /// would jump the queue.
    func testNewHabitSortsLastAfterReorder() throws {
        let a = TestHelpers.makeHabit(name: "A", createdAt: Date(timeIntervalSince1970: 100))
        let b = TestHelpers.makeHabit(name: "B", createdAt: Date(timeIntervalSince1970: 200))
        [a, b].forEach { context.insert($0) }
        try context.save()

        let vm = HabitsViewModel(modelContext: context)
        vm.moveHabits(from: IndexSet(integer: 1), to: 0) // B, A

        vm.prepareNewHabit()
        vm.habitName = "New"
        vm.saveHabit()

        XCTAssertEqual(vm.activeHabits.map(\.name), ["B", "A", "New"])
    }

    func testFetchHabitsHandlesEmptyDatabase() throws {
        let vm = HabitsViewModel(modelContext: context)
        XCTAssertTrue(vm.habits.isEmpty)
        XCTAssertTrue(vm.activeHabits.isEmpty)
        XCTAssertTrue(vm.archivedHabits.isEmpty)
    }

    func testActiveHabitsSortByCreatedAt() throws {
        let date1 = TestHelpers.dateFromComponents(year: 2025, month: 1, day: 1)
        let date2 = TestHelpers.dateFromComponents(year: 2025, month: 6, day: 15)
        let date3 = TestHelpers.dateFromComponents(year: 2025, month: 12, day: 31)

        let habit3 = TestHelpers.makeHabit(name: "Third", createdAt: date3)
        let habit1 = TestHelpers.makeHabit(name: "First", createdAt: date1)
        let habit2 = TestHelpers.makeHabit(name: "Second", createdAt: date2)

        // Insert in non-chronological order
        context.insert(habit3)
        context.insert(habit1)
        context.insert(habit2)
        try context.save()

        let vm = HabitsViewModel(modelContext: context)
        let activeNames = vm.activeHabits.map { $0.name }

        XCTAssertEqual(activeNames, ["First", "Second", "Third"])
    }

    // MARK: - Create Habit

    func testSaveNewHabitCreatesHabit() throws {
        let vm = HabitsViewModel(modelContext: context)
        vm.prepareNewHabit()
        vm.habitName = "Smoking"
        vm.habitDescription = "Quit smoking"
        vm.selectedColorHex = "#FF3B30"
        vm.selectedIconName = "cigarette.fill"

        vm.saveHabit()

        XCTAssertEqual(vm.habits.count, 1)
        XCTAssertEqual(vm.habits.first?.name, "Smoking")
        XCTAssertEqual(vm.habits.first?.habitDescription, "Quit smoking")
        XCTAssertEqual(vm.habits.first?.colorHex, "#FF3B30")
        XCTAssertEqual(vm.habits.first?.iconName, "cigarette.fill")
    }

    func testSaveHabitTrimsWhitespace() throws {
        let vm = HabitsViewModel(modelContext: context)
        vm.prepareNewHabit()
        vm.habitName = "  Smoking  "

        vm.saveHabit()

        XCTAssertEqual(vm.habits.first?.name, "Smoking")
    }

    func testSaveHabitConvertsEmptyDescriptionToNil() throws {
        let vm = HabitsViewModel(modelContext: context)
        vm.prepareNewHabit()
        vm.habitName = "Test"
        vm.habitDescription = ""

        vm.saveHabit()

        XCTAssertNil(vm.habits.first?.habitDescription)
    }

    func testSaveHabitRejectsEmptyName() throws {
        let vm = HabitsViewModel(modelContext: context)
        vm.prepareNewHabit()
        vm.habitName = "   "

        vm.saveHabit()

        XCTAssertTrue(vm.habits.isEmpty)
    }

    func testCanSaveValidation() throws {
        let vm = HabitsViewModel(modelContext: context)
        vm.habitName = ""
        XCTAssertFalse(vm.canSave)

        vm.habitName = "   "
        XCTAssertFalse(vm.canSave)

        vm.habitName = "Valid"
        XCTAssertTrue(vm.canSave)
    }

    // MARK: - Edit Habit

    func testSaveHabitUpdatesExisting() throws {
        let habit = TestHelpers.makeHabit(name: "Old Name")
        context.insert(habit)
        try context.save()

        let vm = HabitsViewModel(modelContext: context)
        vm.prepareEditHabit(habit)

        XCTAssertEqual(vm.habitName, "Old Name")
        XCTAssertTrue(vm.isEditing)

        vm.habitName = "New Name"
        vm.saveHabit()

        XCTAssertEqual(vm.habits.first?.name, "New Name")
    }

    func testPrepareEditPopulatesFormFields() throws {
        let habit = TestHelpers.makeHabit(
            name: "Test",
            habitDescription: "Desc",
            colorHex: "#FF0000",
            iconName: "star.fill"
        )
        context.insert(habit)
        try context.save()

        let vm = HabitsViewModel(modelContext: context)
        vm.prepareEditHabit(habit)

        XCTAssertEqual(vm.habitName, "Test")
        XCTAssertEqual(vm.habitDescription, "Desc")
        XCTAssertEqual(vm.selectedColorHex, "#FF0000")
        XCTAssertEqual(vm.selectedIconName, "star.fill")
    }

    func testPrepareEditWithNilDescriptionUsesEmptyString() throws {
        let habit = TestHelpers.makeHabit(name: "Test", habitDescription: nil)
        context.insert(habit)
        try context.save()

        let vm = HabitsViewModel(modelContext: context)
        vm.prepareEditHabit(habit)

        XCTAssertEqual(vm.habitDescription, "")
    }

    // MARK: - Delete Habit (Cascading)

    func testDeleteHabitRemovesHabitAndEvents() throws {
        let habit = TestHelpers.makeHabit(name: "ToDelete")
        context.insert(habit)

        let event1 = TestHelpers.makeEvent(habit: habit, outcome: "resisted")
        let event2 = TestHelpers.makeEvent(habit: habit, outcome: "gave_in")
        context.insert(event1)
        context.insert(event2)
        try context.save()

        let vm = HabitsViewModel(modelContext: context)
        XCTAssertEqual(vm.habits.count, 1)

        vm.confirmDelete(habit)
        XCTAssertTrue(vm.showDeleteConfirmation)

        vm.deleteHabit()

        XCTAssertTrue(vm.habits.isEmpty)

        // Verify events are also deleted
        let eventDescriptor = FetchDescriptor<TemptationEvent>()
        let remainingEvents = try context.fetch(eventDescriptor)
        XCTAssertTrue(remainingEvents.isEmpty)
    }

    func testDeleteHabitWithNoEvents() throws {
        let habit = TestHelpers.makeHabit(name: "NoEvents")
        context.insert(habit)
        try context.save()

        let vm = HabitsViewModel(modelContext: context)
        vm.confirmDelete(habit)
        vm.deleteHabit()

        XCTAssertTrue(vm.habits.isEmpty)
    }

    func testDeleteHabitDoesNothingWithoutConfirm() throws {
        let habit = TestHelpers.makeHabit()
        context.insert(habit)
        try context.save()

        let vm = HabitsViewModel(modelContext: context)
        // Call delete without setting habitToDelete
        vm.deleteHabit()

        XCTAssertEqual(vm.habits.count, 1)
    }

    func testCancelDeleteResetsState() throws {
        let habit = TestHelpers.makeHabit()
        context.insert(habit)
        try context.save()

        let vm = HabitsViewModel(modelContext: context)
        vm.confirmDelete(habit)
        XCTAssertTrue(vm.showDeleteConfirmation)
        XCTAssertNotNil(vm.habitToDelete)

        vm.cancelDelete()
        XCTAssertFalse(vm.showDeleteConfirmation)
        XCTAssertNil(vm.habitToDelete)
        XCTAssertEqual(vm.habits.count, 1)
    }

    // MARK: - Delete All Data (issue #89)

    func testDeleteAllDataLeavesOnlyFreshSettingsAndDefaultTags() throws {
        try seedEveryModel(in: context)
        try assertEveryModelIsSeeded(in: ModelContext(container))

        let vm = HabitsViewModel(modelContext: context)
        XCTAssertEqual(vm.habits.count, 1)
        vm.deleteAllData(legacyStore: nil, exportFile: missingFile)

        XCTAssertTrue(vm.habits.isEmpty, "the list must refetch, not keep showing deleted habits")
        // A second context reads only what was saved, so a wipe left pending in
        // the first one fails here.
        try assertOnlyFreshSettingsAndDefaultTags(in: ModelContext(container))
    }

    /// The same wipe over the split the app ships with: the user's data in one
    /// store, the contact cache in another. The store is then reopened, because
    /// "deleted" has to mean gone from the disk and not just from memory.
    func testDeleteAllDataClearsBothStoresOnDisk() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        try autoreleasepool {
            let context = ModelContext(try makeSplitContainer(in: directory))
            try seedEveryModel(in: context)
        }
        try autoreleasepool {
            let context = ModelContext(try makeSplitContainer(in: directory))
            try assertEveryModelIsSeeded(in: context)
            HabitsViewModel(modelContext: context).deleteAllData(legacyStore: nil, exportFile: missingFile)
        }

        let reopened = ModelContext(try makeSplitContainer(in: directory))
        try assertOnlyFreshSettingsAndDefaultTags(in: reopened)
    }

    /// Two copies of the data live outside the stores: the database the app used
    /// before the App Group, and the last export.
    func testDeleteAllDataRemovesTheLegacyStoreAndTheLastExport() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let legacy = directory.appendingPathComponent("default.store")
        let export = directory.appendingPathComponent("resistor-export.json")
        let bystander = directory.appendingPathComponent("Resistor.store")
        for path in [legacy.path, legacy.path + "-shm", legacy.path + "-wal", export.path, bystander.path] {
            try "data".write(toFile: path, atomically: true, encoding: .utf8)
        }

        HabitsViewModel(modelContext: context).deleteAllData(legacyStore: legacy, exportFile: export)

        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["Resistor.store"])
    }

    /// When the App Group copy fails, the app runs on the legacy store in place.
    /// It must be emptied, never unlinked: later logs would go to a file that no
    /// longer exists.
    func testDeleteAllDataKeepsALegacyStoreThatIsInUse() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let live = directory.appendingPathComponent("Resistor.store")

        try autoreleasepool {
            let context = ModelContext(try makeSplitContainer(in: directory))
            try seedEveryModel(in: context)
            HabitsViewModel(modelContext: context).deleteAllData(legacyStore: live, exportFile: missingFile)
            XCTAssertTrue(FileManager.default.fileExists(atPath: live.path))

            context.insert(TestHelpers.makeHabit(name: "Logged afterwards"))
            try context.save()
        }

        let reopened = ModelContext(try makeSplitContainer(in: directory))
        XCTAssertEqual(try reopened.fetch(FetchDescriptor<Habit>()).map(\.name), ["Logged afterwards"])
        XCTAssertEqual(try reopened.fetchCount(FetchDescriptor<TemptationEvent>()), 0)
    }

    /// Stands in for the export where a test isn't about it, so the wipe never
    /// reaches the simulator's real files.
    private var missingFile: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("no-such-export.json")
    }

    /// `SharedModelContainer.makeContainer()`'s two configurations, without
    /// CloudKit and in a directory of the test's own.
    private func makeSplitContainer(in directory: URL) throws -> ModelContainer {
        try ModelContainer(
            for: SharedModelContainer.schema,
            configurations: [
                ModelConfiguration(
                    schema: SharedModelContainer.cloudSchema,
                    url: directory.appendingPathComponent("Resistor.store"),
                    cloudKitDatabase: .none
                ),
                ModelConfiguration(
                    "ContactPlaces",
                    schema: SharedModelContainer.localSchema,
                    url: directory.appendingPathComponent("ContactPlaces.store"),
                    cloudKitDatabase: .none
                )
            ]
        )
    }

    /// At least one row of all six models. The tags are one default and one the
    /// user made, and there are two settings rows, because CloudKit can deliver a
    /// duplicate and the wipe has to clear both.
    private func seedEveryModel(in context: ModelContext) throws {
        let habit = TestHelpers.makeHabit(name: "Smoking")
        context.insert(habit)
        for _ in 0..<3 {
            context.insert(TestHelpers.makeEvent(habit: habit, contextTags: ["Bored"]))
        }
        context.insert(Place(name: "Home", latitude: 37.7749, longitude: -122.4194))
        context.insert(ContactPlace(name: "Dana", latitude: 37.7749, longitude: -122.4194))
        context.insert(ContextTag(name: "Bored"))
        context.insert(ContextTag(name: "After work"))
        for _ in 0..<2 {
            let settings = UserSettings()
            settings.hasCompletedOnboarding = true
            context.insert(settings)
        }
        try context.save()
    }

    /// Guards the tests above against passing over a store that was empty anyway.
    private func assertEveryModelIsSeeded(in context: ModelContext, line: UInt = #line) throws {
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Habit>()), 1, line: line)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TemptationEvent>()), 3, line: line)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Place>()), 1, line: line)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ContactPlace>()), 1, line: line)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ContextTag>()), 2, line: line)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<UserSettings>()), 2, line: line)
    }

    private func assertOnlyFreshSettingsAndDefaultTags(in context: ModelContext, line: UInt = #line) throws {
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Habit>()), 0, "habits survived", line: line)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TemptationEvent>()), 0, "events survived", line: line)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Place>()), 0, "saved places survived", line: line)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ContactPlace>()), 0,
                       "contact matches survived", line: line)

        let settings = try context.fetch(FetchDescriptor<UserSettings>())
        XCTAssertEqual(settings.map(\.hasCompletedOnboarding), [false],
                       "exactly one settings row, with onboarding not completed", line: line)

        // createdAt order is the order the Log screen shows the chips in.
        let tags = try context.fetch(FetchDescriptor<ContextTag>(sortBy: [SortDescriptor(\.createdAt)]))
        XCTAssertFalse(ContextTag.defaultNames.isEmpty, line: line)
        XCTAssertEqual(tags.map(\.name), ContextTag.defaultNames,
                       "exactly the default tags, in their own order", line: line)
    }

    // MARK: - Archive/Unarchive

    func testArchiveHabit() throws {
        let habit = TestHelpers.makeHabit(name: "ToArchive")
        context.insert(habit)
        try context.save()

        let vm = HabitsViewModel(modelContext: context)
        vm.archiveHabit(habit)

        XCTAssertTrue(habit.isArchived)
        XCTAssertEqual(vm.archivedHabits.count, 1)
        XCTAssertTrue(vm.activeHabits.isEmpty)
    }

    func testUnarchiveHabit() throws {
        let habit = TestHelpers.makeHabit(name: "Archived", isArchived: true)
        context.insert(habit)
        try context.save()

        let vm = HabitsViewModel(modelContext: context)
        vm.unarchiveHabit(habit)

        XCTAssertFalse(habit.isArchived)
        XCTAssertEqual(vm.activeHabits.count, 1)
        XCTAssertTrue(vm.archivedHabits.isEmpty)
    }

    // MARK: - Sheet State Management

    func testPrepareNewHabitResetsFormFields() throws {
        let vm = HabitsViewModel(modelContext: context)

        // Set some values
        vm.habitName = "Old"
        vm.habitDescription = "Old Desc"
        vm.selectedColorHex = "#FF0000"
        vm.selectedIconName = "star.fill"

        vm.prepareNewHabit()

        XCTAssertEqual(vm.habitName, "")
        XCTAssertEqual(vm.habitDescription, "")
        XCTAssertEqual(vm.selectedColorHex, HabitsViewModel.availableColors[0].hex)
        XCTAssertEqual(vm.selectedIconName, "circle.fill")
        XCTAssertTrue(vm.showAddHabitSheet)
        XCTAssertFalse(vm.isEditing)
    }

    func testDismissSheetResetsAllState() throws {
        let vm = HabitsViewModel(modelContext: context)

        vm.habitName = "Test"
        vm.habitDescription = "Desc"
        vm.selectedColorHex = "#FF0000"
        vm.selectedIconName = "star.fill"
        vm.showAddHabitSheet = true

        vm.dismissSheet()

        XCTAssertFalse(vm.showAddHabitSheet)
        XCTAssertNil(vm.habitToEdit)
        XCTAssertEqual(vm.habitName, "")
        XCTAssertEqual(vm.habitDescription, "")
        XCTAssertEqual(vm.selectedColorHex, HabitsViewModel.availableColors[0].hex)
        XCTAssertEqual(vm.selectedIconName, "circle.fill")
    }

    // MARK: - Static Data

    func testAvailableColorsNotEmpty() {
        XCTAssertFalse(HabitsViewModel.availableColors.isEmpty)
        for color in HabitsViewModel.availableColors {
            XCTAssertFalse(color.name.isEmpty)
            XCTAssertTrue(color.hex.hasPrefix("#"))
        }
    }

    func testAvailableIconsNotEmpty() {
        XCTAssertFalse(HabitsViewModel.availableIcons.isEmpty)
        for icon in HabitsViewModel.availableIcons {
            XCTAssertFalse(icon.isEmpty)
        }
    }

    /// Swatches are identified by hex in `ForEach`, and a duplicate name would
    /// give VoiceOver two "Teal"s.
    func testColorsAreDistinct() {
        let hexes = HabitsViewModel.availableColors.map(\.hex)
        let names = HabitsViewModel.availableColors.map(\.name)
        XCTAssertEqual(Set(hexes).count, hexes.count, "duplicate hex in the palette")
        XCTAssertEqual(Set(names).count, names.count, "duplicate name in the palette")
    }

    /// A habit colour is drawn as ink on both a white card and a black one, so
    /// nothing may sit near either end. Doesn't police "muted" — saturation is a
    /// design judgement — only the lightness that would actually stop rendering.
    func testColorsAreMidTone() {
        for color in HabitsViewModel.availableColors {
            let hex = color.hex.dropFirst()
            let value = Int(hex, radix: 16) ?? 0
            let channels = [(value >> 16) & 0xFF, (value >> 8) & 0xFF, value & 0xFF]
            let lightness = Double(channels.max()! + channels.min()!) / 2 / 255
            XCTAssertGreaterThan(lightness, 0.40, "\(color.name) (\(color.hex)) is too dark")
            XCTAssertLessThan(lightness, 0.80, "\(color.name) (\(color.hex)) is too light")
        }
    }

    /// `allIcons` silently drops a symbol this OS can't draw, which is right for
    /// an SDK-newer symbol and wrong for a typo — the typo would just never
    /// appear in the grid. This is the only thing that tells them apart.
    func testEveryCatalogIconIsARealSymbol() {
        let missing = (HabitsViewModel.availableIcons + HabitsViewModel.iconCatalog)
            .filter { UIImage(systemName: $0) == nil }
        XCTAssertEqual(missing, [], "not SF Symbols on this OS")
    }

    /// A keyword whose key isn't in the catalogue can never match anything.
    func testEveryKeywordedIconIsInTheCatalog() {
        let known = Set(HabitsViewModel.availableIcons + HabitsViewModel.iconCatalog)
        let orphans = HabitsViewModel.iconKeywords.keys.filter { !known.contains($0) }.sorted()
        XCTAssertEqual(orphans, [], "keywords for symbols not in the catalog")
    }

    func testEmptyIconQueryReturnsTheSuggestedSet() {
        XCTAssertEqual(HabitsViewModel.icons(matching: ""), HabitsViewModel.availableIcons)
        XCTAssertEqual(HabitsViewModel.icons(matching: "   "), HabitsViewModel.availableIcons)
    }

    func testIconSearchMatchesNamesAndKeywords() {
        // By name, with the dot reading as a space.
        XCTAssertTrue(HabitsViewModel.icons(matching: "run").contains("figure.run"))
        XCTAssertTrue(HabitsViewModel.icons(matching: "saucer").contains("cup.and.saucer.fill"))

        // By keyword — nothing in the name says "coffee".
        XCTAssertTrue(HabitsViewModel.icons(matching: "coffee").contains("cup.and.saucer.fill"))
        XCTAssertTrue(HabitsViewModel.icons(matching: "gambling").contains("dice.fill"))

        // Apple ships no cigarette symbol, so the word has to reach a stand-in
        // or the app's most likely habit has nothing to search for.
        XCTAssertTrue(HabitsViewModel.icons(matching: "cigarette").contains("smoke.fill"))

        // Every word has to match, so a second one narrows.
        XCTAssertTrue(HabitsViewModel.icons(matching: "figure swim").contains("figure.pool.swim"))
        XCTAssertFalse(HabitsViewModel.icons(matching: "figure swim").contains("figure.run"))

        XCTAssertEqual(HabitsViewModel.icons(matching: "zzzzz"), [])
    }

    func testIconSearchIsCaseInsensitive() {
        XCTAssertEqual(
            HabitsViewModel.icons(matching: "Coffee"),
            HabitsViewModel.icons(matching: "coffee")
        )
    }
}
