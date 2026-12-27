import Foundation
import Testing

@testable import Console

/// The order of the panel's sections and which show, kept in made-up settings.
@MainActor
final class SectionsTests {
    private let id = "SectionsTests.\(UUID().uuidString)"
    private let names = ["Power", "Tools", "Interface", "Storage"]
    private var defaults: UserDefaults { UserDefaults(suiteName: id)! }
    deinit { UserDefaults.standard.removePersistentDomain(forName: id) }

    private func sections() -> Sections {
        let sections = Sections(names, defaults: defaults)
        for name in names { sections.measure(name, height: 100) }
        sections.didScroll(.init(offset: 0, end: 0, height: 520))
        return sections
    }

    @Test func remembersTheOrderAfterReopening() {
        let first = sections()
        #expect(first.names == names)
        first.drag("Storage", from: 400, to: 380)
        first.drag("Storage", from: 400, to: 10)
        #expect(first.names == ["Storage", "Power", "Tools", "Interface"])
        first.drop()
        #expect(first.lifted == nil)
        #expect(sections().names == ["Storage", "Power", "Tools", "Interface"])
    }

    @Test func movesOnlyPastHalfOfTheNext() {
        let sections = sections()
        sections.drag("Power", from: 0, to: 60)
        #expect(sections.names == names)
        sections.drag("Power", from: 0, to: 64)
        #expect(sections.names == ["Tools", "Power", "Interface", "Storage"])
        sections.drag("Power", from: 0, to: 0)
        #expect(sections.names == names)
        sections.drop()
    }

    @Test func followsThePageScrollingUnderneath() {
        let sections = sections()
        sections.drag("Power", from: 0, to: 4)
        sections.didScroll(.init(offset: 250, end: 300, height: 520))
        #expect(sections.lifted?.top == 254)
        #expect(sections.names.firstIndex(of: "Power") == 2)
        sections.drop()
    }

    @Test func movesWithoutDragging() {
        let sections = sections()
        #expect(!sections.canMove("Power", by: -1))
        sections.move("Power", by: 1)
        #expect(sections.names == ["Tools", "Power", "Interface", "Storage"])
        #expect(self.sections().names == sections.names)
    }

    /// Its switch changes in a task of its own.
    private func flip(_ name: String, in sections: Sections) async throws {
        let before = sections.isShown(name)
        sections.card(name)?.toggle()
        for _ in 0..<100 where sections.isShown(name) == before { try await Task.sleep(for: .milliseconds(10)) }
        #expect(sections.isShown(name) != before)
    }

    @Test func aHiddenSectionStaysHiddenAndComesBackInPlace() async throws {
        let first = sections()
        #expect(first.shown == names)
        try await flip("Tools", in: first)
        #expect(first.shown == ["Power", "Interface", "Storage"])
        let second = sections()
        #expect(second.shown == ["Power", "Interface", "Storage"])
        try await flip("Tools", in: second)
        #expect(second.shown == names)
    }

    @Test func movingPassesOverHiddenSections() async throws {
        let sections = sections()
        try await flip("Tools", in: sections)
        #expect(sections.canMove("Interface", by: -1))
        sections.move("Interface", by: -1)
        #expect(sections.shown == ["Interface", "Power", "Storage"])
        #expect(!sections.canMove("Interface", by: -1))
        #expect(sections.names == ["Interface", "Tools", "Power", "Storage"])
    }

    @Test func draggingLeavesNoRoomForHiddenSections() async throws {
        let sections = sections()
        try await flip("Tools", in: sections)
        // Power is 100 tall and a section's gap below it, so the next one starts at 124.
        sections.drag("Interface", from: 124, to: 60)
        #expect(sections.lifted?.top == 60)
        #expect(sections.shown == ["Interface", "Power", "Storage"])
        sections.drop()
        #expect(self.sections().names == ["Interface", "Tools", "Power", "Storage"])
    }

    @Test func newSectionsGoWhereTheyBelongAndOldOnesGo() {
        #expect(Sections.merge([], with: names) == names)
        #expect(
            Sections.merge(["Storage", "Gone", "Interface", "Power"], with: names)
                == ["Storage", "Interface", "Power", "Tools"])
        #expect(Sections.merge(["Storage", "Tools"], with: names) == ["Power", "Storage", "Tools", "Interface"])
    }
}
