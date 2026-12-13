import BearfeedCore
import Observation
import UIKit
import UserNotifications

final class BearfeedAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     willFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                           willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}

@MainActor @Observable
final class FavoriteMealNotifications {
    private let center = UNUserNotificationCenter.current()
    private let identifierPrefix = "favorite-meal."
    private(set) var authorization: UNAuthorizationStatus = .notDetermined
    private(set) var requestingPermission = false
    private(set) var permissionFailed = false
    private(set) var schedulingFailed = false
    private(set) var nextReminder: Date?

    @ObservationIgnored private var queuedUpdate: (content: CalendarContent, settings: FamilySettings)?
    @ObservationIgnored private var updating = false

    func requestPermission() async {
        guard !requestingPermission else { return }
        requestingPermission = true
        defer { requestingPermission = false }

        permissionFailed = false
        if await center.notificationSettings().authorizationStatus == .notDetermined {
            do {
                _ = try await center.requestAuthorization(options: [.alert, .sound])
            } catch {
                permissionFailed = true
            }
        }
        authorization = await center.notificationSettings().authorizationStatus
    }

    func update(content: CalendarContent, settings: FamilySettings) {
        queuedUpdate = (content, settings)
        guard !updating else { return }
        updating = true

        Task {
            while let update = queuedUpdate {
                queuedUpdate = nil
                await reconcile(content: update.content, settings: update.settings)
            }
            updating = false
        }
    }

    private func reconcile(content: CalendarContent, settings: FamilySettings) async {
        let status = await center.notificationSettings().authorizationStatus
        authorization = status
        let pending = await center.pendingNotificationRequests()
        guard queuedUpdate == nil else { return }

        let existing = pending.filter { $0.identifier.hasPrefix(identifierPrefix) }
        let existingByID = Dictionary(uniqueKeysWithValues: existing.map { ($0.identifier, $0) })
        let allowed = status == .authorized || status == .provisional || status == .ephemeral
        // Prefer the earliest reminders and leave room for other pending requests.
        let capacity = max(0, 64 - (pending.count - existing.count))
        let calendar = Calendar.current
        let desired = allowed ? Array(content.upcomingFavoriteMealReminders(after: .now, settings: settings,
                                                                              in: calendar.timeZone).prefix(capacity)) : []
        let desiredIDs = Set(desired.map { identifier(for: $0) })
        let obsolete = existing.map(\.identifier).filter { !desiredIDs.contains($0) }
        if !obsolete.isEmpty { center.removePendingNotificationRequests(withIdentifiers: obsolete) }

        var next: Date?
        var failed = false
        for reminder in desired {
            guard queuedUpdate == nil else { return }
            guard reminder.fireDate > .now else { continue }
            let id = identifier(for: reminder)
            let body = reminder.meals.formatted(.list(type: .and))
            let old = existingByID[id]
            let oldTrigger = old?.trigger as? UNCalendarNotificationTrigger
            // Leave the calendar and time zone unspecified so iOS matches the device's wall clock.
            let components = calendar.dateComponents([.era, .year, .month, .day, .hour, .minute, .second],
                                                     from: reminder.fireDate)
            if old?.content.body != body || oldTrigger?.dateComponents != components {
                do {
                    try await center.add(request(at: components, identifier: id, body: body))
                } catch {
                    if old != nil { center.removePendingNotificationRequests(withIdentifiers: [id]) }
                    failed = true
                    continue
                }
            }
            if next == nil { next = reminder.fireDate }
        }
        nextReminder = next
        schedulingFailed = failed
    }

    private func identifier(for reminder: FavoriteMealReminder) -> String {
        identifierPrefix + reminder.schoolDate.id
    }

    private func request(at components: DateComponents, identifier: String, body: String) -> UNNotificationRequest {
        let message = UNMutableNotificationContent()
        message.title = String(localized: "A favorite meal tomorrow")
        message.body = body
        message.sound = .default

        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(identifier: identifier, content: message, trigger: trigger)
    }
}
