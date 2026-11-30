import Foundation

/// Pausing stops the program's clock; resuming starts it again where it stopped (fixed 30 Nov 2026).
///
/// Before this fix, a resume after a day or more moved the whole program day to today but slid only the sets still
/// to do. Sets already done stayed at today's times, ahead of the slid ones, so sets that had been missed came back
/// as due, one after another. Now the paused day moves as one piece, so at most one set is due on resume and missed
/// sets stay missed.
extension ScheduleEngine {
    /// The run input after a pause that started at `pausedAt` ends at `now`.
    ///
    /// - Paused partway through a day: that day carries on from where it stopped. The set that was due is due now,
    ///   and the rest keep their spacing from now.
    /// - Paused after the day's sets were over: the next program day starts on the resume day (or tomorrow, if the
    ///   resume is the same night).
    /// - Paused before the day's first set: that day starts fresh at wake time on the resume day.
    public static func resumed(_ input: RunInput, pausedAt: CivilDateTime, now: CivilDateTime) -> RunInput {
        var run = input
        guard now > pausedAt, let programDay = input.dayNumber(on: pausedAt.date) else { return run }
        let atPause = resolve(input, now: pausedAt)
        let sets = atPause.day(programDay)?.sets ?? []
        let started = sets.contains { $0.grid <= pausedAt }
        let remaining = sets.contains { $0.status == .upcoming }
        var dayGap = now.date.dayNumber - pausedAt.date.dayNumber

        if started && !remaining {
            // The day was over: the next day begins on the resume day.
            dayGap = max(dayGap - 1, 0)
            moveDays(&run, by: dayGap)
            return run
        }
        moveDays(&run, by: dayGap)
        guard started else {
            // Not begun: the day starts at wake on the resume day, as planned.
            return run
        }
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
