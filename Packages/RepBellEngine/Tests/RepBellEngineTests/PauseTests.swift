import XCTest
@testable import RepBellEngine

/// Pause and resume (fixed 30 Nov 2026): resuming after days away brings back one due set at most, never a run of
/// missed sets one after another.
final class PauseTests: XCTestCase {
    private let start = CivilDate(year: 2026, month: 11, day: 23) // Monday
    private let wake = ClockTime(hour: 7)
    private let bed = ClockTime(hour: 23)

    private func at(_ date: CivilDate, _ hour: Int, _ minute: Int = 0) -> CivilDateTime {
        CivilDateTime(date: date, hour: hour, minute: minute)
    }

    /// Day 1 tested; on Day 2 (Tuesday) every other set before noon done, the rest left.
    private func dayTwoInput() -> RunInput {
        var input = RunInput(dayOneMax: 50, wake: wake, bed: bed, start: start,
                             events: [.test(day: 1, reps: 50, at: at(start, 7, 5))])
        let tuesday = start.addingDays(1)
        let plan = ScheduleEngine.resolve(input, now: at(tuesday, 6)).day(2)?.sets ?? []
        for set in plan where set.index % 2 == 0 && set.grid < at(tuesday, 12) {
            input.events.append(.done(day: 2, index: set.index, at: set.grid.adding(minutes: 2)))
        }
        return input
    }

    private func due(_ run: ResolvedRun, now: CivilDateTime) -> [ScheduledSet] {
        run.days.flatMap(\.sets).filter { $0.status == .upcoming && ($0.alert.map { $0 <= now } ?? false) }
    }

    func testResumingDaysLaterBringsBackAtMostOneDueSet() {
        let input = dayTwoInput()
        let tuesday = start.addingDays(1)
        let pausedAt = at(tuesday, 20, 7)
        let before = ScheduleEngine.resolve(input, now: pausedAt)
        let thursday = start.addingDays(3)
        let now = at(thursday, 7, 19)
        let resumed = ScheduleEngine.resumed(input, pausedAt: pausedAt, now: now)
        let after = ScheduleEngine.resolve(resumed, now: now)

        // Still Day 2: it carries on where it stopped.
        XCTAssertEqual(resumed.dayNumber(on: now.date), 2)
        XCTAssertLessThanOrEqual(due(after, now: now).count, 1)
        XCTAssertEqual(due(after, now: now).map(\.index), due(before, now: pausedAt).map(\.index))

        let beforeSets = before.day(2)?.sets ?? []
        let afterSets = after.day(2)?.sets ?? []
        // Missed sets stay missed; done stay done; the rest keep their spacing from now.
        for old in beforeSets {
            guard let new = afterSets.first(where: { $0.index == old.index }) else { return XCTFail("set \(old.index) lost") }
            XCTAssertEqual(new.status, old.status, "set \(old.index)")
            XCTAssertEqual(pausedAt.minutes(until: old.grid), now.minutes(until: new.grid), "set \(old.index)")
        }
    }

    func testLoggingTheDueSetAfterResumeDoesNotBringAnother() {
        var input = dayTwoInput()
        let tuesday = start.addingDays(1)
        let pausedAt = at(tuesday, 20, 7)
        let now = at(start.addingDays(3), 7, 19)
        input = ScheduleEngine.resumed(input, pausedAt: pausedAt, now: now)
        for _ in 0..<3 {
            guard let set = due(ScheduleEngine.resolve(input, now: now), now: now).first else { break }
            input.events.append(.done(day: set.day, index: set.index, at: now))
        }
        let logged = input.events.filter { if case .done(2, _, let when) = $0 { return when == now } else { return false } }
        XCTAssertLessThanOrEqual(logged.count, 1)
    }

    func testPausedAfterTheDayEndedResumesOnTheNextDay() {
        let input = dayTwoInput()
        let tuesday = start.addingDays(1)
        let pausedAt = at(tuesday, 23, 30)
        let wednesday = start.addingDays(2)
        let thursday = start.addingDays(3)
        let nextMorning = ScheduleEngine.resumed(input, pausedAt: pausedAt, now: at(wednesday, 7, 19))
        XCTAssertEqual(nextMorning.dayNumber(on: wednesday), 3)
        let twoDaysLater = ScheduleEngine.resumed(input, pausedAt: pausedAt, now: at(thursday, 7, 19))
        XCTAssertEqual(twoDaysLater.dayNumber(on: thursday), 3)
        XCTAssertTrue(twoDaysLater.shifts.isEmpty)
        let after = ScheduleEngine.resolve(twoDaysLater, now: at(thursday, 7, 19))
        XCTAssertLessThanOrEqual(due(after, now: at(thursday, 7, 19)).count, 1)
        XCTAssertFalse(after.day(2)?.sets.contains { $0.status == .upcoming } ?? true)
    }

    func testPausedBeforeTheDayBeganStartsItFreshAtWake() {
        let input = dayTwoInput().withoutDayTwo()
        let tuesday = start.addingDays(1)
        let thursday = start.addingDays(3)
        let resumed = ScheduleEngine.resumed(input, pausedAt: at(tuesday, 6), now: at(thursday, 9, 30))
        XCTAssertEqual(resumed.dayNumber(on: thursday), 2)
        XCTAssertTrue(resumed.shifts.isEmpty)
        let first = ScheduleEngine.resolve(resumed, now: at(thursday, 6)).day(2)?.sets.min { $0.index < $1.index }
        XCTAssertEqual(first?.grid.date, thursday)
    }

    func testResponseTimesBeforeThePauseStayTheSame() {
        let input = dayTwoInput()
        let tuesday = start.addingDays(1)
        let pausedAt = at(tuesday, 20, 7)
        let now = at(start.addingDays(3), 7, 19)
        let before = InsightsEngine.run(input, now: pausedAt)
        let after = InsightsEngine.run(ScheduleEngine.resumed(input, pausedAt: pausedAt, now: now), now: now)
        XCTAssertEqual(after.medianResponseMinutes, before.medianResponseMinutes)
        XCTAssertEqual(after.onTimePercent, before.onTimePercent)
        XCTAssertEqual(after.setsDone, before.setsDone)
    }

    func testTwoPausesOnOneDayAddUp() {
        let input = dayTwoInput()
        let tuesday = start.addingDays(1)
        let first = ScheduleEngine.resumed(input, pausedAt: at(tuesday, 13), now: at(tuesday, 14))
        let second = ScheduleEngine.resumed(first, pausedAt: at(tuesday, 15), now: at(tuesday, 15, 30))
        XCTAssertEqual(second.shifts.map(\.minutes), [60, 30])
        let now = at(tuesday, 15, 30)
        let run = ScheduleEngine.resolve(second, now: now)
        XCTAssertLessThanOrEqual(due(run, now: now).count, 1)
        let plain = ScheduleEngine.resolve(input, now: at(tuesday, 6)).day(2)?.sets ?? []
        let moved = run.day(2)?.sets ?? []
        for set in plain {
            XCTAssertEqual(moved.first { $0.index == set.index }?.grid, set.grid.adding(minutes: 90), "set \(set.index)")
        }
    }

    func testAShiftSavedBeforeTheFixStillReads() throws {
        let json = #"{"day":2,"minutes":60}"#
        let shift = try JSONDecoder().decode(TimeShift.self, from: Data(json.utf8))
        XCTAssertNil(shift.eventsBefore)
    }
}

private extension RunInput {
    func withoutDayTwo() -> RunInput {
        var copy = self
        copy.events = events.filter { if case .done(2, _, _) = $0 { return false } else { return true } }
        return copy
    }
}
