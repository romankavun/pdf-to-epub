@testable import AppModel
import Corrections
import LayoutAnalysis
import Testing

@MainActor
@Suite("ProjectModel listeners")
struct ProjectModelListenerTests {
    /// Keeps the number of blocks the project had each time it was told.
    @MainActor
    private final class Follower {
        var heard: [Int] = []

        func follow(_ project: ProjectModel) {
            project.tell(self) { [unowned project] follower in
                follower.heard.append(project.conversion.locatedBlocks.count)
            }
        }
    }

    private let project = ProjectModel(base: projectConversion())
    private let first = BlockAnchor(projectConversion().locatedBlocks[0].source)

    @Test("two listeners both hear every change, undo and redo, at once and with the project up to date")
    func everyListenerHears() {
        let followers = [Follower(), Follower()]
        followers.forEach { $0.follow(project) }

        project.setType(.ignored, for: first)
        project.undo()
        project.redo()
        project.ignoreWord("Журавeль")

        for follower in followers {
            #expect(follower.heard == [4, 5, 4, 4])
        }
    }

    @Test("a call that changes nothing is not told")
    func nothingChanged() {
        let follower = Follower()
        follower.follow(project)
        project.ignoreWord("Журавeль")
        project.setType(.ignored, for: first)
        follower.heard = []

        project.setType(.ignored, for: first)
        project.ignoreWord("журавeль")
        project.merge(first, with: first)
        project.redo()

        #expect(follower.heard.isEmpty)
    }

    @Test("one listener that stops or goes away leaves the other listening")
    func stopping() {
        let staying = Follower(), stopping = Follower()
        var leaving: Follower? = Follower()
        weak let gone = leaving
        stopping.follow(project)
        leaving?.follow(project)
        staying.follow(project)

        project.stopTelling(stopping)
        leaving = nil
        #expect(gone == nil)
        project.setType(.ignored, for: first)

        #expect(staying.heard == [4])
        #expect(stopping.heard.isEmpty)
        #expect(project.listeners.count == 1)
    }
}
