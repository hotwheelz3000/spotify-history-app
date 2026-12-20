import SwiftUI

/// ‹ March 2024 › — pick a month, a year or all time.
struct PeriodBar: View {
    @Environment(HistoryStore.self) private var store

    var body: some View {
        HStack {
            stepButton(-1, "chevron.left")
            Spacer()
            Menu {
                Button("All time") { store.filter = PeriodFilter() }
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
                    Text(store.filter.title).fontWeight(.semibold)
                    Image(systemName: "chevron.down").font(.caption.weight(.bold))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Capsule().fill(Color.white.opacity(0.1)))
            }
            Spacer()
            stepButton(1, "chevron.right")
        }
        .padding(.horizontal)
    }

    private func stepButton(_ step: Int, _ icon: String) -> some View {
        let next = store.neighbor(step)
        return Button {
            if let next { store.filter = next }
        } label: {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .frame(width: 36, height: 36)
        }
        .disabled(next == nil)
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
        .background(.bar)
    }
}

extension TopBar where Extra == EmptyView {
    init() { self.extra = { EmptyView() } }
}
