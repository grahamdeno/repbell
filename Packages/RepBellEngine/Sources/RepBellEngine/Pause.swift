import Foundation

/// Pause and resume (fixed 30 Nov 2026).
///
/// Before this fix, a resume after a day or more moved the whole program day to today but slid only the sets still
/// to do. Sets already done stayed at today's times, ahead of the slid ones, so sets that had been missed came back
/// as due, one after another. Now a resume on a later day starts the next program day, a resume the same day moves
/// the rest of that day as one piece, and nothing rings after the day's last allowed time.
extension ScheduleEngine {
    /// The run input after a pause that started at `pausedAt` ends at `now`.
    ///
    /// - Resumed the same day it was paused: the day carries on from where it stopped. The set that was due is due
    ///   now, and the rest keep their spacing from now; any that would land after the day's last allowed time count
    ///   as missed and never ring.
    /// - Resumed on a later day, once the paused day had begun: that day's leftover sets count as missed, and the
    ///   next program day starts on the resume day (decision of 30 Nov 2026).
    /// - Paused before the day's first set: that day starts fresh at wake time on the resume day.
    public static func resumed(_ input: RunInput, pausedAt: CivilDateTime, now: CivilDateTime) -> RunInput {
        var run = input
        guard now > pausedAt, let programDay = input.dayNumber(on: pausedAt.date) else { return run }
        let atPause = resolve(input, now: pausedAt)
        let sets = atPause.day(programDay)?.sets ?? []
        let started = sets.contains { $0.grid <= pausedAt }
        let remaining = sets.contains { $0.status == .upcoming }
        var dayGap = now.date.dayNumber - pausedAt.date.dayNumber

        guard started else {
            // Not begun: the day starts at wake on the resume day, as planned.
            moveDays(&run, by: dayGap)
            return run
        }
        if dayGap > 0 || !remaining {
            // A later day, or the day was over: leftovers count as missed and the next day begins on the resume day.
            moveDays(&run, by: max(dayGap - 1, 0))
            return run
        }
        // The same day: carry on.
        let slide = now.minutes - pausedAt.minutes
        if slide != 0 {
            run.shifts.append(TimeShift(day: programDay, minutes: slide, eventsBefore: run.events.count))
        }
        return run
    }

    private static func moveDays(_ run: inout RunInput, by days: Int) {
        guard days > 0 else { return }
        run.start = run.start.addingDays(days)
        run.events = run.events.map { $0.adding(days: days) }
    }
}

extension RunInput {
    /// Removes one logged event (undoing a Busy hour), keeping each pause's count of events before it right.
    public mutating func removeEvent(at index: Int) {
        guard events.indices.contains(index) else { return }
        events.remove(at: index)
        for shift in shifts.indices {
            if let before = shifts[shift].eventsBefore, before > index {
                shifts[shift].eventsBefore = before - 1
            }
        }
    }
}
