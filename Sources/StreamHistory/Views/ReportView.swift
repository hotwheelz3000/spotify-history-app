import SwiftUI

/// What an import found: totals, then each file's dates and plays.
struct ReportView: View {
    let report: ImportReport
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ReportList(report: report)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
        .preferredColorScheme(Theme.scheme)
        .tint(Theme.accent)
    }
}

struct ReportList: View {
    let report: ImportReport

    var body: some View {
        List {
            Section {
                LabeledContent("Song plays in these files", value: report.read.formatted())
                LabeledContent("New plays added", value: report.added.formatted())
                if report.alreadyHad > 0 {
                    LabeledContent("Already in your history", value: report.alreadyHad.formatted())
                }
                if report.notSongs > 0 {
                    LabeledContent("Podcasts and other, left out", value: report.notSongs.formatted())
                }
                LabeledContent("Your history now", value: Fmt.plays(report.totalPlays))
                LabeledContent("Days with plays", value: report.totalDays.formatted())
            } footer: {
                if report.cutOff {
                    Text("The zip was cut off, so some of your history is missing. Download it again from Spotify's email and import it. The missing plays will be added.")
                        .foregroundStyle(.orange)
                } else if !report.hasProblem {
                    Text("Every song play in every file was read.")
                }
            }
            Section("Files") {
                ForEach(report.files) { FileRow(file: $0) }
            }
        }
        .navigationTitle("Import summary")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct FileRow: View {
    let file: FileReport

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(file.name)
                .font(.subheadline.weight(.semibold))
            if let first = file.firstTs, let last = file.lastTs {
                Text("\(Fmt.date(first)) – \(Fmt.date(last)) · \(Fmt.plays(file.plays))")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
            if let problem = file.problem {
                Text(problem).font(.footnote).foregroundStyle(.orange)
            }
            if file.unreadable > 0 {
                Text("\(file.unreadable.formatted()) entries had no date and couldn't be added.")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
