import SwiftUI

@main
struct PhoneApp: App {
    @UIApplicationDelegateAdaptor private var delegate: Delegate

    var body: some Scene {
        WindowGroup { PhoneView().environment(delegate.link).environment(delegate.sleep) }
    }

    /// Both start here, because Health may open the app in the background without any screen.
    final class Delegate: NSObject, UIApplicationDelegate {
        let link = PhoneLink()
        let sleep = SleepWatcher()

        func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
            link.start()
            sleep.resume()
            return true
        }
    }
}

struct PhoneView: View {
    @Environment(PhoneLink.self) private var link
    @Environment(SleepWatcher.self) private var sleep
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(t("A test app. Everything it sends is made up. Delete it afterwards.", "测试应用。它发送的内容都是虚构的，用完请删除。"))
                }
                Section(t("The Apple Watch", "Apple Watch")) {
                    fact(t("Paired", "已配对"), link.isPaired)
                    fact(t("Test app installed there", "手表上已安装测试应用"), link.isInstalled)
                    fact(t("Reachable now", "现在可连接"), link.isReachable)
                    fact(t("On the watch face in use", "在当前表盘上"), link.isOnFace)
                    LabeledContent(t("Sends to the watch face left today", "今天剩余的表盘发送次数"), value: "\(link.faceSendsLeft)")
                }
                Section {
                    Button(t("Send a result", "发送结果")) { link.send(.context) }
                    Button(t("Send a result to the watch face", "发送结果到表盘")) { link.send(.face) }
                    Button(t("Send a deletion", "发送删除"), role: .destructive) { link.sendDeletion() }
                    if let sent = link.lastSent { Text(t("Sent no. \(sent.number) at \(sent.sentAt.clock): \(sent.title)", "已于 \(sent.sentAt.clock) 发送第 \(sent.number) 条：\(sent.title)")) }
                    if let problem = link.problem { Text(verbatim: problem).foregroundStyle(.red) }
                } header: {
                    Text(t("Send", "发送"))
                } footer: {
                    Text(t("A result expires after 10 minutes.", "结果在 10 分钟后过期。"))
                }
                Section(t("Answers from the Watch", "手表的回复")) {
                    ForEach(link.answers) { a in
                        LabeledContent {
                            Text(verbatim: String(format: "%.1f s", a.seconds)).monospacedDigit()
                        } label: {
                            Text(t("No. \(a.number)", "第 \(a.number) 条") + (a.isDeletion ? t(", deletion", "，删除") : a.way == .face ? t(", watch face", "，表盘") : ""))
                            Text(a.wasOpen ? t("The Watch app was open", "手表应用当时已打开") : t("The Watch app was closed", "手表应用当时已关闭"))
                        }
                    }
                    if link.answers.isEmpty { Text(t("None yet", "还没有")) }
                }
                Section {
                    Button(t("Start watching for new sleep", "开始等待新的睡眠数据")) { Task { await sleep.start() } }
                    LabeledContent(t("In the background", "后台读取"), value: sleep.state)
                    ForEach(sleep.log, id: \.self) { Text(verbatim: $0).font(.footnote) }
                } header: {
                    Text(t("Health in the background", "后台读取健康数据"))
                } footer: {
                    Text(t("It only notes when it was woken and whether Health could be read. It keeps nothing about your sleep.", "只记录何时被唤醒，以及当时能否读取健康数据，不保存任何睡眠内容。"))
                }
                Section {
                    Button(t("Copy the results", "拷贝结果")) { UIPasteboard.general.string = results }
                } footer: {
                    Text(t("Times and yes or no only. No health data.", "只包含时间和是否成功，不含健康数据。"))
                }
            }
            .navigationTitle(t("PulseMood trial", "PulseMood 试验"))
        }
        .onChange(of: scenePhase) { _, _ in link.refresh() }
    }

    private func fact(_ title: String, _ value: Bool) -> some View { LabeledContent(title, value: value ? t("Yes", "是") : t("No", "否")) }

    private var results: String {
        (["paired \(link.isPaired), installed \(link.isInstalled), on face \(link.isOnFace), face sends left \(link.faceSendsLeft)",
          "problem: \(link.problem ?? "none")", "background: \(sleep.state)"]
            + link.answers.map { "no. \($0.number) \($0.way.rawValue)\($0.isDeletion ? " deletion" : ""): \(String(format: "%.1f", $0.seconds)) s, watch app \($0.wasOpen ? "open" : "closed")" }
            + sleep.log).joined(separator: "\n")
    }
}
