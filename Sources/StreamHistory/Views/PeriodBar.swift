import SwiftUI

/// ‹ March 2024 › — pick a day, a month, a year or all time.
struct PeriodBar: View {
    @Environment(HistoryStore.self) private var store
    @State private var pickingDay = false

    var body: some View {
        HStack {
            stepButton(-1, "chevron.left")
            Spacer()
            Menu {
                Button("All time") { store.filter = PeriodFilter() }
                Button("Pick a day…", systemImage: "calendar") { pickingDay = true }
                ForEach(store.years.reversed(), id: \.self) { y in
                    Menu(String(y)) {
                        Button("All of \(String(y))") { store.filter = PeriodFilter(year: y) }
                        ForEach((store.monthsByYear[y] ?? []).reversed(), id: \.self) { m in
                            Button(Fmt.monthName(m)) { store.filter = PeriodFilter(year: y, month: m) }
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                    Text(store.filter.title).font(.app(14, .bold))
                    Image(systemName: "chevron.down").font(.caption.weight(.bold))
                }
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 16)
                .frame(minHeight: 36)
                .background(Capsule().fill(Theme.surface))
            }
            Spacer()
            stepButton(1, "chevron.right")
        }
        .padding(.horizontal)
        .sheet(isPresented: $pickingDay) { DayPicker() }
    }

    private func stepButton(_ step: Int, _ icon: String) -> some View {
        let next = store.neighbor(step)
        return Button {
            if let next { store.filter = next }
        } label: {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(next == nil ? Theme.line : Theme.text)
                .frame(width: 44, height: 44)
        }
        .disabled(next == nil)
        .accessibilityLabel(step < 0 ? "Earlier" : "Later")
    }
}

/// A calendar for jumping to one day.
struct DayPicker: View {
    @Environment(HistoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now

    var body: some View {
        NavigationStack {
            VStack {
                if let range = store.dateRange {
                    DatePicker("Day", selection: $date, in: range, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal)
            .navigationTitle("Pick a day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Show") {
                        store.filter = PeriodFilter(day: Fmt.dayNumber(date))
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .themedScreen()
        .preferredColorScheme(Theme.scheme)
        .tint(Theme.accent)
        .onAppear {
            let start = store.filter.range.map { Fmt.date(fromDay: clampDay($0.lowerBound)) } ?? .now
            if let range = store.dateRange { date = min(max(start, range.lowerBound), range.upperBound) }
        }
    }

    /// 20240000 (a year) or 20240300 (a month) -> its first real day.
    private func clampDay(_ day: Int32) -> Int32 {
        let month = max(day / 100 % 100, 1)
        return day / 10_000 * 10_000 + month * 100 + max(day % 100, 1)
    }
}

/// The period bar plus anything else that sits under the title.
struct TopBar<Extra: View>: View {
    @ViewBuilder var extra: () -> Extra

    var body: some View {
        VStack(spacing: 10) {
            PeriodBar()
            extra()
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Theme.bg)
    }
}

extension TopBar where Extra == EmptyView {
    init() { self.extra = { EmptyView() } }
}
