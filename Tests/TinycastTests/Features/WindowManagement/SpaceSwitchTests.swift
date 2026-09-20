import Foundation
import Testing

@testable import Tinycast

extension WindowManagementSuite {
    @Suite("Space Switch")
    struct SpaceSwitchTests {
        @Test func aSwipeReadsRightFromPositiveProgressOrVelocity() {
            #expect(SpaceSwitchState.isRightSwipe(progress: 0.5))
            #expect(!SpaceSwitchState.isRightSwipe(progress: -0.5))
            #expect(!SpaceSwitchState.isRightSwipe(progress: 0))
            #expect(SpaceSwitchState.isRightSwipe(velocityX: 9999))
            #expect(!SpaceSwitchState.isRightSwipe(velocityX: -9999))
            #expect(!SpaceSwitchState.isRightSwipe(velocityX: 0))
            #expect(SpaceSwitchState.direction(isRightSwipe: true) == .next)
            #expect(SpaceSwitchState.direction(isRightSwipe: false) == .previous)
        }

        @Test(arguments: [true, false])
        func thePostedSignAgreesWithTheSwipeReader(_ naturalScrolling: Bool) throws {
            let travel = 0.1
            let nextSign = SpaceGesture.postingSign(
                direction: .next, naturalScrolling: naturalScrolling)
            let previousSign = SpaceGesture.postingSign(
                direction: .previous, naturalScrolling: naturalScrolling)
            #expect(nextSign == -previousSign, "the two directions post opposite signs")
            let fields = SpaceGesture.instantFields(
                phase: .changed, direction: .next, travel: travel,
                naturalScrolling: naturalScrolling)
            let progress = try #require(
                fields.first(where: { $0.raw == 124 }).flatMap { field -> Double? in
                    guard case .double(let value) = field.value else { return nil }
                    return value
                })
            #expect(SpaceSwitchState.isRightSwipe(progress: progress) == (nextSign > 0))
            #expect(progress != 0, "posted progress never quantizes to a no-op")
        }

        @Test func aStepStopsAtTheFirstAndLastSpace() {
            #expect(SpaceSwitchState.target(direction: .next, spaceCount: 3, activeIndex: 1) == 2)
            #expect(SpaceSwitchState.target(direction: .previous, spaceCount: 3, activeIndex: 1) == 0)
            #expect(
                SpaceSwitchState.target(direction: .previous, spaceCount: 3, activeIndex: 0) == nil,
                "the first Space stays put instead of rubber-banding")
            #expect(
                SpaceSwitchState.target(direction: .next, spaceCount: 3, activeIndex: 2) == nil,
                "the last Space stays put instead of rubber-banding")
            #expect(
                SpaceSwitchState.target(direction: .next, spaceCount: 1, activeIndex: 0) == nil,
                "a lone Space never moves")
            #expect(
                SpaceSwitchState.target(direction: .next, spaceCount: 0, activeIndex: 0) == nil,
                "an unreadable list fails closed on the clamp")
            #expect(
                SpaceSwitchState.target(direction: .next, spaceCount: 3, activeIndex: 9) == nil,
                "an out-of-range active index fails closed")
        }

        @Test func aFreshLandingOverridesTheStaleListForItsDisplayOnly() {
            #expect(SpaceSwitchState.Prediction.window == 0.4)
            var prediction = SpaceSwitchState.Prediction()
            #expect(prediction.base(displayKey: "a", activeIndex: 0, now: 100) == 0)
            prediction.record(displayKey: "a", landingIndex: 1, now: 100)
            #expect(prediction.base(displayKey: "a", activeIndex: 0, now: 100.2) == 1)
            let base = prediction.base(displayKey: "a", activeIndex: 0, now: 100.2)
            let stepped = SpaceSwitchState.target(direction: .next, spaceCount: 4, activeIndex: base)
            #expect(stepped == 2, "a rapid repeat keeps stepping instead of sticking")
            #expect(prediction.base(displayKey: "a", activeIndex: 0, now: 100.5) == 0)
            #expect(prediction.base(displayKey: "b", activeIndex: 0, now: 100.2) == 0)
            #expect(prediction.base(displayKey: "a", activeIndex: 0, now: 99.9) == 0)
            prediction.reset()
            #expect(prediction.base(displayKey: "a", activeIndex: 2, now: 100.2) == 2)
        }

        @Test func ourOwnOutputCarriesTheSyntheticTag() {
            #expect(SpaceGesture.syntheticTag == 0x4E53_5753)
        }
    }
}
