import SpacetileCore
import Testing

struct SpaceMovePlanTests {
    private func window(_ id: WindowID, app: Int32 = 1, on space: Int) -> SpaceMovePlan.Window { .init(id: id, app: app, space: space) }

    @Test func anAppsOnlyWindowIsAssigned() {
        #expect(SpaceMovePlan.steps(moving: [1: 20], windows: [window(1, on: 10)]) == [.assign(app: 1, windows: [1], to: 20)])
    }

    @Test func oneOfSeveralWindowsIsCarried() {
        let steps = SpaceMovePlan.steps(moving: [1: 20], windows: [window(1, on: 10), window(2, on: 10)])
        #expect(steps == [.carry(1, from: 10, to: 20)])
    }

    @Test func aWindowJoiningTheRestOfItsAppIsAssigned() {
        let steps = SpaceMovePlan.steps(moving: [1: 20], windows: [window(1, on: 10), window(2, on: 20)])
        #expect(steps == [.assign(app: 1, windows: [1, 2], to: 20)])
    }

    @Test func aProfileGathersAnAppThenCarriesTheRest() {
        let steps = SpaceMovePlan.steps(moving: [1: 20, 2: 20, 3: 30], windows: [window(1, on: 10), window(2, on: 10), window(3, on: 10)])
        #expect(steps == [.assign(app: 1, windows: [1, 2, 3], to: 20), .carry(3, from: 20, to: 30)])
    }

    @Test func assignmentsComeFirstAndCarriesAreGroupedByStart() {
        let steps = SpaceMovePlan.steps(
            moving: [1: 30, 3: 30, 5: 20],
            windows: [window(1, app: 1, on: 20), window(2, app: 1, on: 20), window(3, app: 2, on: 10), window(4, app: 2, on: 10), window(5, app: 3, on: 10)])
        #expect(steps == [.assign(app: 3, windows: [5], to: 20), .carry(3, from: 10, to: 30), .carry(1, from: 20, to: 30)])
    }

    @Test func windowsAlreadyThereNeedNothing() {
        #expect(SpaceMovePlan.steps(moving: [1: 10], windows: [window(1, on: 10), window(2, on: 20)]) == [])
    }
}
