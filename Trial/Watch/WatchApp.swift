import SwiftUI
import WatchKit

@main
struct WatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: Delegate

    var body: some Scene {
        WindowGroup { WatchView().environment(delegate.link) }
    }

    /// Starts here, because a delivery may open the app in the background without any screen.
    final class Delegate: NSObject, WKApplicationDelegate {
        let link = WatchLink()

        func applicationDidFinishLaunching() { link.start() }

        func handle(_ tasks: Set<WKRefreshBackgroundTask>) {
            for task in tasks {
                if let task = task as? WKWatchConnectivityRefreshBackgroundTask { link.keep(task) } else { task.setTaskCompletedWithSnapshot(false) }
            }
        }
    }
}

struct WatchView: View {
    @Environment(WatchLink.self) private var link
    @Environment(\.redactionReasons) private var redaction
    @Environment(\.isLuminanceReduced) private var isDimmed

    var body: some View {
        List {
            // Goes at the set time also while the app stays open.
            TimelineView(.explicit([.now] + (link.snapshot.map { [$0.expiresAt] } ?? []))) { context in
                if let s = link.snapshot, s.word != nil, s.expiresAt > context.date {
                    VStack(alignment: .leading) {
                        Label(s.title, systemImage: s.symbol).font(.headline).privacySensitive()
                        Text(t("No. \(s.number), sent \(s.sentAt.clock)", "第 \(s.number) 条，\(s.sentAt.clock) 发送")).font(.footnote)
                    }
                } else {
                    Label(t("Nothing here", "没有内容"), systemImage: "circle.dotted")
                }
            }
            if let arrived = link.arrivedAt { fact(t("Arrived", "收到"), arrived.clock) }
            fact(t("Shared with the watch face", "与表盘共享"), Shared.isAllowed ? t("Yes", "是") : t("No", "否"))
            fact(t("Watch face asked", "表盘请求"), link.faceRequests.first.map { "\($0.at.clock), \($0.number.map { t("no. \($0)", "第 \($0) 条") } ?? "–")" } ?? "–")
            if link.refused > 0 { fact(t("Older ones turned down", "已拒绝的旧结果"), "\(link.refused)") }
            fact(t("Hidden now", "当前隐藏"), redaction.contains(.privacy) ? t("Yes", "是") : t("No", "否"))
            fact(t("Dimmed now", "当前变暗"), isDimmed ? t("Yes", "是") : t("No", "否"))
        }
        .onAppear { link.refresh() }
    }

    private func fact(_ title: String, _ value: String) -> some View { LabeledContent(title, value: value).font(.footnote) }
}
