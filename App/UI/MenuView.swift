import SwiftUI

private let lowBalanceThreshold = 200.0
private let mealCurrency = "Kč"

private enum Week: Hashable { case this, next }

struct MenuView: View {
    @Environment(AppModel.self) private var model
    @State private var week = Week.this
    @State private var images: ImageQuery?

    var body: some View {
        let visible = visibleDays(model.days)
        let thisWeek = LocalDay.today.weekStart
        let current = visible.filter { $0.date.weekStart <= thisWeek }
        let later = visible.filter { $0.date.weekStart > thisWeek }
        let hasBoth = !current.isEmpty && !later.isEmpty
        let shown = hasBoth ? (week == .this ? current : later) : visible

        NavigationStack {
            List {
                Section { balanceHeader }

                if let error = model.error {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                        Button(L("retry")) { Task { await model.refreshMenu() } }
                    }
                }

                ForEach(shown) { day in
                    DaySection(day: day, images: $images)
                }
            }
            .overlay {
                if model.days.isEmpty {
                    if model.loading {
                        ProgressView().controlSize(.large)
                    } else if model.error == nil {
                        ContentUnavailableView(L("menu_empty"), systemImage: "fork.knife")
                    }
                }
            }
            .refreshable { await model.refreshMenu(fresh: true) }
            .navigationTitle(L("menu_title"))
            .navigationSubtitle(model.userName ?? L("welcome"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if model.loading && !model.days.isEmpty {
                        ProgressView()
                    } else {
                        Button(L("refresh"), systemImage: "arrow.clockwise") {
                            Task { await model.refreshMenu(fresh: true) }
                        }
                        .disabled(model.loading)
                    }
                }
            }
            .safeAreaBar(edge: .top) {
                if hasBoth {
                    Picker(L("menu_title"), selection: $week) {
                        Text(L("this_week")).tag(Week.this)
                        Text(L("next_week")).tag(Week.next)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.bottom, 4)
                }
            }
            .safeAreaBar(edge: .bottom) { bottomBar }
            .animation(.default, value: model.dirty)
            .animation(.default, value: model.message)
            .sheet(item: $images) { ImageSheet(query: $0) }
            .sensoryFeedback(.selection, trigger: model.selected)
        }
    }

    private var balanceHeader: some View {
        Group {
            if let balance = model.balance {
                LabeledContent {
                    Text(money(balance, mealCurrency))
                        .font(.title2.bold())
                        .foregroundStyle(balance < lowBalanceThreshold ? .red : .primary)
                        .contentTransition(.numericText())
                } label: {
                    Label(L("balance_label"), systemImage: "creditcard")
                }
                if balance < lowBalanceThreshold {
                    Label(L("low_balance"), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
            } else {
                Label(L("balance_unavailable"), systemImage: "creditcard").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var bottomBar: some View {
        VStack(spacing: 10) {
            if let message = model.message {
                Text(message)
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
                    .onTapGesture { model.message = nil }
                    .accessibilityIdentifier("message")
                    .task(id: message) {
                        try? await Task.sleep(for: .seconds(message.contains("\n") ? 10 : 3))
                        if !Task.isCancelled { model.message = nil }
                    }
            }
            if model.dirty {
                GlassEffectContainer {
                    HStack(spacing: 12) {
                        Button { model.discard() } label: {
                            Text(L("discard")).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                        .accessibilityIdentifier("discard")

                        Button { Task { await model.saveChanges() } } label: {
                            Text(L("save_changes")).fontWeight(.semibold).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .accessibilityIdentifier("save")
                    }
                    .controlSize(.large)
                    .disabled(model.loading)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, model.dirty || model.message != nil ? 8 : 0)
    }
}

// MARK: - Days

private func isPlaceholderMeal(_ name: String) -> Bool {
    name.isBlank || name.trimmed.matches(#"^(oběd|obed|polévka|polevka|polievka|jedlo)\s*\d*$"#)
}

private func isHolidayMeal(_ name: String) -> Bool {
    name.matches("nevaří se|nevarí se|nevaříme|nevarime|zavřeno|zavreno|svátek|svatek|nevarí sa|nevari sa|zatvorené|sviatok")
}

private func dayHolidayLines(_ day: MenuDay) -> [String] {
    holidayLines(day.meals.filter { !$0.isSoup }.map(\.name))
}

private func hasRealMeals(_ day: MenuDay) -> Bool {
    !day.noSchool && day.meals.contains { !$0.isSoup && !isHolidayMeal($0.name) && !isPlaceholderMeal($0.name) }
}

private func realMeals(_ meals: [MealOption]) -> [MealOption] {
    meals.filter { !isPlaceholderMeal($0.name) && !isHolidayMeal($0.name) }
}

private func visibleDays(_ days: [MenuDay]) -> [MenuDay] {
    days.enumerated().filter { index, day in
        // Holidays and days off show a card with what the canteen wrote.
        if day.noSchool {
            return (index > 0 && hasRealMeals(days[index - 1])) || !dayHolidayLines(day).isEmpty
        }
        if hasRealMeals(day) { return true }
        return !realMeals(day.meals).isEmpty
    }.map(\.element)
}

private struct DaySection: View {
    @Environment(AppModel.self) private var model
    let day: MenuDay
    @Binding var images: ImageQuery?

    private var groups: [(type: String, meals: [MealOption])] {
        day.groups.map { (type: $0.type, meals: realMeals($0.meals)) }.filter { !$0.meals.isEmpty }
    }

    var body: some View {
        Section {
            if day.noSchool { holiday } else { meals }
        } header: {
            header
        }
        .headerProminence(.increased)
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(formatted(day.date.date, "format_day_full"))
                if !day.noSchool, let deadline = day.deadline {
                    let passed = deadline < Date()
                    Text(L(passed ? "deadline_passed" : "order_until", formatted(deadline, "format_deadline")))
                        .font(.footnote)
                        .foregroundStyle(passed ? .red : .secondary)
                }
            }
            Spacer()
            if !day.noSchool && canCancelDay {
                Button(L("cancel_day"), systemImage: "xmark.bin", role: .destructive) { cancelDay() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
            }
        }
    }

    /// Only when every selected meal of the day can be cancelled.
    private var canCancelDay: Bool {
        let selectedGroups = groups.filter { selection($0.type) != "" }
        return !selectedGroups.isEmpty && selectedGroups.allSatisfy { group in
            group.meals.first(where: \.ordered)?.canCancel ?? true
        }
    }

    private func cancelDay() {
        for group in groups where selection(group.type) != "" {
            model.selected["\(day.date)|\(group.type)"] = ""
        }
    }

    private func selection(_ type: String) -> String { model.selected["\(day.date)|\(type)"] ?? "" }

    private var holiday: some View {
        let lines = dayHolidayLines(day)
        let festive = lines.contains { $0.matches("svátek|svatek|sviatok") }
        return Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(lines.first ?? L("no_cooking")).font(.headline)
                ForEach(lines.dropFirst(), id: \.self) { Text($0) }
                if !lines.isEmpty {
                    Text(L("no_cooking")).font(.footnote).foregroundStyle(.secondary)
                }
            }
        } icon: {
            Image(systemName: festive ? "party.popper" : "calendar.badge.exclamationmark")
        }
    }

    @ViewBuilder private var meals: some View {
        let hasLunch = groups.contains { selection($0.type) != "" }
        ForEach(realMeals(day.meals.filter(\.isSoup))) { soup in
            HStack(spacing: 12) {
                Image(systemName: hasLunch ? "checkmark" : "xmark")
                    .foregroundStyle(hasLunch ? Color.accentColor : .secondary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(soup.name)
                    Text(L(hasLunch ? "soup_with_lunch" : "soup_no_lunch")).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                imageButton("\(L("meal_group_soup")) \(soup.name)", label: L("show_soup_images", soup.name))
            }
        }
        ForEach(groups, id: \.type) { group in
            if group.type != "Jídlo" {
                Text(group.type == "Polévka" ? L("meal_group_soup") : group.type)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tint)
            }
            ForEach(group.meals) { meal in
                row(meal, type: group.type, ordered: group.meals.first(where: \.ordered))
            }
        }
    }

    private func row(_ meal: MealOption, type: String, ordered: MealOption?) -> some View {
        let enabled = (ordered?.canCancel ?? true) && (meal.id == ordered?.id || meal.canOrder)
        let isSelected = selection(type) == meal.id
        var details = [meal.variant]
        if let price = meal.price { details.append(money(price, mealCurrency)) }
        if !enabled { details.append(meal.restriction.nonBlank ?? L("cannot_change")) }

        return HStack(spacing: 12) {
            Button {
                model.selected["\(day.date)|\(type)"] = isSelected ? "" : meal.id
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(meal.name).foregroundStyle(.primary)
                        Text(details.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!enabled || model.loading)
            .opacity(enabled ? 1 : 0.55)
            .accessibilityIdentifier("meal-\(meal.id)")
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            imageButton(meal.name, label: L("show_meal_images", meal.name))
        }
    }

    private func imageButton(_ query: String, label: String) -> some View {
        Button(label, systemImage: "photo") { images = ImageQuery(text: query) }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
    }
}
