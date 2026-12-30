import AppKit
import UserNotifications

/// Owns the store, so the menu bar item and notifications work with the window closed.
/// New asks post a notification when the app is not frontmost; its actions answer the ask.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let store = Store()
    private var categories: Set<UNNotificationCategory> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        store.onNewAsks = { [weak self] asks in self?.notify(asks) }
        store.onClosedAsks = { asks in center.removeDeliveredNotifications(withIdentifiers: asks) }
        Task { await store.connect() }
        Task { await store.mail.connect() }
        #if DEBUG
        // Lets a check show the evidence pane or the command bar without pressing keys.
        let env = ProcessInfo.processInfo.environment
        Task {
            try? await Task.sleep(for: .seconds(1))
            if env["COLONY_ADE_MIRROR"] != nil { store.mirror.showSetup = true }
            if let address = env["COLONY_ADE_OPEN"] { store.open(address) }
            if env["COLONY_ADE_PALETTE"] != nil { store.paletteRequest += 1 }
            if let project = env["COLONY_ADE_PROJECT"].flatMap(Int64.init) { store.pick(project) }
            if let agent = env["COLONY_ADE_AGENT"] { store.select(agent: agent) }
            if let screen = env["COLONY_ADE_SCREEN"].flatMap(Store.Screen.init) { store.show(screen) }
            if let work = env["COLONY_ADE_WORK"].flatMap(Int.init) { store.select(work: work) }
            if env["COLONY_ADE_DETAILS"] != nil { store.showsProject = true }
        }
        #endif
    }

    private func notify(_ asks: [OpenAsk]) {
        guard !NSApp.isActive else { return }
        let center = UNUserNotificationCenter.current()
        for item in asks {
            // One category per set of options, since actions belong to the category.
            let category = "ask:" + item.ask.options.joined(separator: "\u{1F}")
            if !categories.contains(where: { $0.identifier == category }) {
                let actions: [UNNotificationAction] = item.ask.options.isEmpty
                    ? [UNTextInputNotificationAction(identifier: "text", title: "Answer", options: [])]
                    : item.ask.options.enumerated().map {
                        UNNotificationAction(identifier: "option.\($0.offset)", title: $0.element, options: [])
                    }
                categories.insert(UNNotificationCategory(identifier: category, actions: actions, intentIdentifiers: []))
                center.setNotificationCategories(categories)
            }
            let content = UNMutableNotificationContent()
            content.title = item.report.source
            content.body = item.ask.note ? "Note: \(item.ask.question)" : item.ask.question
            content.categoryIdentifier = category
            content.userInfo = ["ask": item.ask.address, "options": item.ask.options]
            center.add(UNNotificationRequest(identifier: item.ask.address, content: content, trigger: nil))
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        guard let ask = info["ask"] as? String else { return }
        let options = info["options"] as? [String] ?? []
        var answer: String?
        if let reply = response as? UNTextInputNotificationResponse {
            answer = reply.userText
        } else if response.actionIdentifier.hasPrefix("option."),
                  let index = Int(response.actionIdentifier.dropFirst("option.".count)),
                  options.indices.contains(index) {
            answer = options[index]
        }
        await MainActor.run {
            if let answer {
                store.answer(ask, with: answer)
            } else {
                NSApp.activate()
            }
        }
    }
}
