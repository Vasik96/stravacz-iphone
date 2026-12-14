import SwiftUI

/// Meals picked up in the canteen (`vydej`), newest first, grouped by month.
struct IssuedView: View {
    @Environment(AppModel.self) private var model

    private var months: [(month: YearMonth, meals: [IssuedMeal])] {
        let grouped = Dictionary(grouping: model.issued.value ?? []) { YearMonth($0.date) }
        return grouped.keys.sorted(by: >).map { ($0, grouped[$0]!) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(months, id: \.month) { group in
                    Section {
                        ForEach(group.meals.indices, id: \.self) { row(group.meals[$0]) }
                    } header: {
                        HStack {
                            Text(formatted(group.month.firstDay.date, "format_month"))
                            Spacer()
                            Text("\(group.meals.count)")
                        }
                    }
                }
            }
            .overlay {
                if let meals = model.issued.value {
                    if meals.isEmpty {
                        ContentUnavailableView(L("issued_empty_title"), systemImage: "takeoutbag.and.cup.and.straw",
                                               description: Text(L("issued_empty_body")))
                    }
                } else if let error = model.issued.error, !model.issued.isLoading {
                    ContentUnavailableView {
                        Label(L("load_failed"), systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error)
                    } actions: {
                        Button(L("retry")) { Task { await model.loadIssued() } }.buttonStyle(.glassProminent)
                    }
                } else {
                    ProgressView().controlSize(.large)
                }
            }
            .refreshable { await uncancelled { await model.loadIssued() } }
            .navigationTitle(L("issued_title"))
            .task { if model.issued.isIdle { await uncancelled { await model.loadIssued() } } }
        }
    }

    private func row(_ meal: IssuedMeal) -> some View {
        let symbol = meal.byName ? "person.text.rectangle" : meal.issued ? "checkmark.circle.fill" : "hourglass"
        let color: Color = meal.byName ? .red : meal.issued ? .accentColor : .secondary
        let status = meal.byName ? L("issued_by_name") : meal.issued ? L("issued_at", meal.time) : L("not_issued")
        return HStack(spacing: 12) {
            Image(systemName: symbol).font(.title2).foregroundStyle(color).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text([formatted(meal.date.date, "format_day_short"), meal.type].filter { !$0.isEmpty }.joinToString(" · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(meal.name)
                Text(status).font(.footnote).foregroundStyle(meal.byName ? .red : .secondary)
            }
            Spacer(minLength: 0)
            if meal.count != "1" { Text(L("issued_count", meal.count)).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
    }
}

private extension Array where Element == String {
    func joinToString(_ separator: String) -> String { joined(separator: separator) }
}
