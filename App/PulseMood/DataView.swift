import SwiftUI

enum DataPage: String { case overview, sampling, coverage, feasibility, recovery, suggestions, tone, watch }

/// Everything about the data itself: reading it, what there is of it, and the technical pages.
struct DataView: View {
    @Binding var path: [DataPage]

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    link("Overview", "heart.text.square", .overview)
                } footer: {
                    Text("Read Health data, keep a record, choose the main watch, or delete what is saved.")
                }
                Section {
                    link("Sampling", "waveform.path.ecg", .sampling)
                    link("Coverage", "clock", .coverage)
                    link("Feasibility", "checklist", .feasibility)
                } footer: {
                    Text("How often your data is recorded, and what it can support.")
                }
                Section {
                    link("Recovery results", "chart.bar", .recovery)
                } header: {
                    Text("Technical details")
                } footer: {
                    Text("How often each recovery result would have appeared on your past nights. It helps to choose the limit.")
                }
                Section {
                    link("Breathing suggestions", "wind", .suggestions)
                } footer: {
                    Text("How often PulseMood would have suggested a minute of breathing. It only counts.")
                }
                Section {
                    link("Character and tone", "text.bubble", .tone)
                } footer: {
                    Text("The small character on Today, and how the line below the result is said.")
                }
                Section {
                    link("Apple Watch", "applewatch", .watch)
                } footer: {
                    Text("Shows the last result on your Apple Watch as well. Off at first.")
                }
            }
            .navigationTitle("Data")
            .navigationDestination(for: DataPage.self) { page in
                switch page {
                case .overview: OverviewView()
                case .sampling: SamplingView()
                case .coverage: CoverageView()
                case .feasibility: FeasibilityView()
                case .recovery: RecoveryCalibrationView()
                case .suggestions: SuggestionCountView()
                case .tone: ToneView()
                case .watch: AppleWatchView()
                }
            }
        }
    }

    private func link(_ title: LocalizedStringKey, _ image: String, _ page: DataPage) -> some View {
        NavigationLink(value: page) { Label(title, systemImage: image) }
            .accessibilityIdentifier("data-\(page.rawValue)")
    }
}
