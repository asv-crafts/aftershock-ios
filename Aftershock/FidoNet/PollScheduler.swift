//
//  PollScheduler.swift
//  Aftershock
//
//  Schedules automatic Binkp polling at user-configured daily times (HH:mm),
//  using a foreground RunLoop timer while active and BGAppRefreshTask in the background.
//

import Foundation
#if canImport(BackgroundTasks)
import BackgroundTasks
#endif

public struct ScheduledPollTime: Codable, Equatable, Hashable, Comparable, CustomStringConvertible {
    public let hour: Int
    public let minute: Int

    public init?(hour: Int, minute: Int) {
        guard (0...23).contains(hour), (0...59).contains(minute) else {
            return nil
        }
        self.hour = hour
        self.minute = minute
    }

    /// Parses `"HH:mm"` or `"H:mm"` (24-hour clock).
    public init?(string: String) {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let h = Int(parts[0]),
              let m = Int(parts[1]),
              (0...23).contains(h),
              (0...59).contains(m) else {
            return nil
        }
        self.hour = h
        self.minute = m
    }

    public var formatted: String {
        return String(format: "%02d:%02d", hour, minute)
    }

    public var description: String {
        return formatted
    }

    public static func < (lhs: ScheduledPollTime, rhs: ScheduledPollTime) -> Bool {
        if lhs.hour != rhs.hour {
            return lhs.hour < rhs.hour
        }
        return lhs.minute < rhs.minute
    }

    /// Parses a comma/semicolon/whitespace-separated list of `"HH:mm"` times into a sorted, unique array.
    public static func parseList(_ raw: String) throws -> [ScheduledPollTime] {
        let normalized = raw
            .replacingOccurrences(of: ",", with: " ")
            .replacingOccurrences(of: ";", with: " ")
        let tokens = normalized.split(whereSeparator: { $0.isWhitespace })
        var unique = Set<ScheduledPollTime>()
        for token in tokens {
            guard let parsed = ScheduledPollTime(string: String(token)) else {
                throw SettingsHelper.SettingsError.badAutoPollTimes
            }
            unique.insert(parsed)
        }
        return unique.sorted()
    }

    /// Formats a list of scheduled times as `"08:00, 20:00"`.
    public static func formatList(_ times: [ScheduledPollTime]) -> String {
        return Array(Set(times)).sorted().map { $0.formatted }.joined(separator: ", ")
    }
}

public final class PollScheduler {

    public static let shared = PollScheduler()
    public static let backgroundTaskIdentifier = "com.asvcorp.Aftershock.binkp.poll"
    public static let scheduleChangedNotification = Notification.Name("AftershockPollScheduleDidChange")

    private var foregroundTimer: Timer?
    private var hasRegisteredBackgroundTask = false
    private let stateLock = NSLock()
    private var _nextScheduledPollDate: Date?

    public var nextScheduledPollDate: Date? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _nextScheduledPollDate
    }

    private init() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(settingsDidChange),
            name: GlobalSettings.settingsChangedNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        foregroundTimer?.invalidate()
    }

    /// Calculates the earliest upcoming fire date strictly after `now` for the given daily times.
    public static func nextFireDate(
        from now: Date,
        times: [ScheduledPollTime],
        calendar: Calendar = .current
    ) -> Date? {
        let sorted = Array(Set(times)).sorted()
        guard !sorted.isEmpty else { return nil }

        let todayComponents = calendar.dateComponents([.year, .month, .day], from: now)
        for time in sorted {
            var candidateComps = todayComponents
            candidateComps.hour = time.hour
            candidateComps.minute = time.minute
            candidateComps.second = 0
            if let candidate = calendar.date(from: candidateComps),
               candidate.timeIntervalSince(now) >= 1.0 {
                return candidate
            }
        }

        // All times for today have passed; pick the first scheduled time tomorrow.
        guard let startOfToday = calendar.date(from: todayComponents),
              let tomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) else {
            return nil
        }
        let tomorrowComponents = calendar.dateComponents([.year, .month, .day], from: tomorrow)
        var firstTomorrow = tomorrowComponents
        firstTomorrow.hour = sorted[0].hour
        firstTomorrow.minute = sorted[0].minute
        firstTomorrow.second = 0
        return calendar.date(from: firstTomorrow)
    }

    /// Registers the iOS BackgroundTasks handler. Must be called during `didFinishLaunchingWithOptions`.
    public func registerBackgroundTask() {
        #if canImport(BackgroundTasks)
        if #available(iOS 13.0, *) {
            guard !hasRegisteredBackgroundTask else { return }
            hasRegisteredBackgroundTask = true
            BGTaskScheduler.shared.register(
                forTaskWithIdentifier: PollScheduler.backgroundTaskIdentifier,
                using: nil
            ) { [weak self] task in
                guard let refreshTask = task as? BGAppRefreshTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                self?.handleBackgroundRefresh(task: refreshTask)
            }
        }
        #endif
    }

    /// Recomputes and arms (or disarms) the foreground timer and background refresh schedule.
    public func refreshSchedule() {
        let work = { [weak self] in
            guard let self = self else { return }
            self.foregroundTimer?.invalidate()
            self.foregroundTimer = nil

            guard let settings = GlobalSettings.instance.settings,
                  settings.autoPollEnabled,
                  !settings.autoPollTimes.isEmpty,
                  let nextDate = PollScheduler.nextFireDate(from: Date(), times: settings.autoPollTimes) else {
                self.setNextDate(nil)
                self.cancelBackgroundRefresh()
                self.postScheduleChanged()
                return
            }

            self.setNextDate(nextDate)

            let timer = Timer(fire: nextDate, interval: 0, repeats: false) { [weak self] _ in
                self?.executeScheduledForegroundPoll()
            }
            RunLoop.main.add(timer, forMode: .common)
            self.foregroundTimer = timer

            self.scheduleBackgroundRefreshIfNeeded()
            self.postScheduleChanged()
        }

        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    /// Submits a `BGAppRefreshTaskRequest` for the next scheduled poll time (for background execution).
    public func scheduleBackgroundRefreshIfNeeded() {
        #if canImport(BackgroundTasks)
        if #available(iOS 13.0, *) {
            guard let settings = GlobalSettings.instance.settings,
                  settings.autoPollEnabled,
                  !settings.autoPollTimes.isEmpty,
                  let nextDate = PollScheduler.nextFireDate(from: Date(), times: settings.autoPollTimes) else {
                cancelBackgroundRefresh()
                return
            }

            let request = BGAppRefreshTaskRequest(identifier: PollScheduler.backgroundTaskIdentifier)
            request.earliestBeginDate = nextDate
            do {
                try BGTaskScheduler.shared.submit(request)
            } catch {
                // Simulator or restricted environments may reject background task submission; foreground timer remains active.
                Logger.instance.log(message: "Scheduler: background refresh scheduling skipped (\(error.localizedDescription))")
            }
        }
        #endif
    }

    private func cancelBackgroundRefresh() {
        #if canImport(BackgroundTasks)
        if #available(iOS 13.0, *) {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: PollScheduler.backgroundTaskIdentifier)
        }
        #endif
    }

    @objc private func settingsDidChange() {
        refreshSchedule()
    }

    private func executeScheduledForegroundPoll() {
        guard let settings = GlobalSettings.instance.settings, settings.autoPollEnabled else {
            refreshSchedule()
            return
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        let timeLabel = formatter.string(from: Date())

        if PollManager.shared.isBusy {
            Logger.instance.log(message: "Scheduler: skipped scheduled poll (\(timeLabel)) because another poll is active")
            refreshSchedule()
            return
        }

        Logger.instance.log(message: "Scheduler: starting scheduled poll (\(timeLabel))")
        PollManager.shared.startPoll { [weak self] _ in
            self?.refreshSchedule()
        }
    }

    #if canImport(BackgroundTasks)
    @available(iOS 13.0, *)
    private func handleBackgroundRefresh(task: BGAppRefreshTask) {
        // Schedule the next occurrence first so recurring daily polls continue even if this run expires.
        scheduleBackgroundRefreshIfNeeded()

        guard let settings = GlobalSettings.instance.settings, settings.autoPollEnabled else {
            task.setTaskCompleted(success: true)
            return
        }

        Logger.instance.log(message: "Scheduler: running background scheduled poll")

        task.expirationHandler = {
            Logger.instance.log(message: "Scheduler: background poll expired by iOS")
            PollManager.shared.cancelPoll()
        }

        PollManager.shared.startPoll { result in
            switch result {
            case .success:
                task.setTaskCompleted(success: true)
            case .failure:
                task.setTaskCompleted(success: false)
            }
        }
    }
    #endif

    private func setNextDate(_ date: Date?) {
        stateLock.lock()
        _nextScheduledPollDate = date
        stateLock.unlock()
    }

    private func postScheduleChanged() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: PollScheduler.scheduleChangedNotification, object: nil)
        }
    }
}
