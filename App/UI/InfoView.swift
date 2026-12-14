import SwiftUI

struct InfoView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            List {
                canteen
                account
                statement
                messages
            }
            .refreshable { await uncancelled { await model.loadInfo() } }
            .navigationTitle(L("info_title"))
            .task { if model.canteenInfo.isIdle { await uncancelled { await model.loadInfo() } } }
        }
    }

    /// Content once loaded, the error if it failed, a spinner until then.
    @ViewBuilder private func content<T>(_ load: Load<T>, @ViewBuilder _ body: (T) -> some View) -> some View {
        if let value = load.value {
            body(value)
        } else if let error = load.error, !load.isLoading {
            Section {
                Label {
                    VStack(alignment: .leading) {
                        Text(L("load_failed"))
                        Text(error).font(.footnote).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }
        } else {
            Section { ProgressView().frame(maxWidth: .infinity) }
        }
    }

    private func detail(_ title: String, _ value: String, _ symbol: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).foregroundStyle(.primary)
            }
        } icon: {
            Image(systemName: symbol)
        }
    }

    @ViewBuilder private func linked(_ title: String, _ value: String, _ symbol: String, _ url: URL?) -> some View {
        if let url {
            Link(destination: url) { detail(title, value, symbol) }
        } else {
            detail(title, value, symbol).textSelection(.enabled)
        }
    }

    private var canteen: some View {
        content(model.canteenInfo) { canteen in
            let address = [canteen.street, [canteen.zip, canteen.city].filter { !$0.isBlank }.joined(separator: " ")]
                .filter { !$0.isBlank }.joined(separator: ", ")
            Section(L("info_canteen")) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(canteen.name).font(.headline)
                        if !canteen.version.isBlank {
                            Text(L("info_system_version", canteen.version)).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                } icon: {
                    Image(systemName: "fork.knife")
                }
                if !address.isEmpty { linked(L("info_address"), address, "mappin.and.ellipse", mapURL(canteen, address)) }
                if !canteen.email.isBlank { linked(L("info_email"), canteen.email, "envelope", URL(string: "mailto:\(canteen.email)")) }
                if !canteen.phone.isBlank {
                    linked(L("info_phone"), canteen.phone, "phone", URL(string: "tel:\(canteen.phone.filter { !$0.isWhitespace })"))
                }
                if !canteen.web.isBlank {
                    let shown = canteen.web.replacingOccurrences(of: "^https?://", with: "", options: .regularExpression)
                    linked(L("info_web"), shown, "globe", URL(string: canteen.web.hasPrefix("http") ? canteen.web : "https://\(canteen.web)"))
                }
                if !canteen.bankAccount.isBlank { linked(L("info_bank_account"), canteen.bankAccount, "building.columns", nil) }
            }
        }
    }

    private func mapURL(_ canteen: CanteenInfo, _ address: String) -> URL? {
        var components = URLComponents(string: "https://maps.apple.com/")!
        if let latitude = canteen.latitude, let longitude = canteen.longitude {
            components.queryItems = [URLQueryItem(name: "ll", value: "\(latitude),\(longitude)"), URLQueryItem(name: "q", value: canteen.name)]
        } else {
            components.queryItems = [URLQueryItem(name: "q", value: address)]
        }
        return components.url
    }

    private var account: some View {
        content(model.account) { account in
            Section(L("info_account")) {
                ForEach(account.balances.indices, id: \.self) { index in
                    let balance = account.balances[index]
                    let suffix = account.balances.count > 1 ? " · \(balance.name)" : ""
                    if let current = balance.current {
                        LabeledContent(L("info_current_balance") + suffix, value: money(current, account.currency))
                    }
                    if let after = balance.afterOrders {
                        LabeledContent {
                            Text(money(after, account.currency)).foregroundStyle(after < 0 ? .red : .secondary)
                        } label: {
                            Text(L("info_after_orders") + suffix)
                            Text(L("info_after_orders_body"))
                        }
                    }
                }
                if !account.variableSymbol.isBlank {
                    LabeledContent(L("info_variable_symbol"), value: account.variableSymbol).textSelection(.enabled)
                }
                let who = [account.fullName, account.className.isBlank ? "" : L("info_class", account.className)]
                    .filter { !$0.isBlank }.joined(separator: " · ")
                detail(L("info_user"), [who, account.userId].filter { !$0.isBlank }.joined(separator: "\n"), "person")
            }
        }
    }

    private var statement: some View {
        let currency = model.account.value?.currency ?? "Kč"
        let month = model.statementMonth
        let current = model.statement.value
        return Group {
            Section {
                HStack {
                    Button(L("info_previous_month"), systemImage: "chevron.left") {
                        Task { await model.loadStatement(month.adding(months: -1)) }
                    }
                    .disabled(model.statement.isLoading || current?.firstMonth.map { month <= $0 } == true)
                    Spacer()
                    Text(formatted(month.firstDay.date, "format_month")).font(.headline)
                    Spacer()
                    Button(L("info_next_month"), systemImage: "chevron.right") {
                        Task { await model.loadStatement(month.adding(months: 1)) }
                    }
                    .disabled(model.statement.isLoading || current?.lastMonth.map { month >= $0 } == true)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)

                if let current {
                    amount(L("info_opening_balance"), current.opening, currency)
                    amount(L("info_payments_total"), current.paymentsTotal, currency)
                    amount(L("info_charges_total"), current.charges, currency)
                    amount(L("info_closing_balance"), current.closing, currency)
                } else if let error = model.statement.error {
                    Text(error).foregroundStyle(.red)
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            } header: {
                Text(L("info_statement"))
            }

            if let current {
                Section(L("info_payments")) {
                    if current.payments.isEmpty {
                        Text(L("info_no_payments")).foregroundStyle(.secondary)
                    }
                    ForEach(current.payments.indices, id: \.self) { index in
                        let payment = current.payments[index]
                        LabeledContent {
                            Text(payment.amount.map { money($0, currency) } ?? "")
                        } label: {
                            Text(payment.description)
                            if let date = payment.date { Text(formatted(date.date, "format_date")) }
                        }
                    }
                }
                if !current.orders.isEmpty {
                    Section(L("info_orders")) {
                        ForEach(current.orders.indices, id: \.self) { index in
                            let order = current.orders[index]
                            LabeledContent {
                                Text(order.total.map { money($0, currency) } ?? "")
                            } label: {
                                Text(order.description)
                                Text(order.unitPrice.map { L("info_order_line", order.count, money($0, currency)) } ?? order.count)
                            }
                        }
                    }
                }
            }
        }
        .opacity(model.statement.isLoading ? 0.5 : 1)
    }

    @ViewBuilder private func amount(_ title: String, _ value: Double?, _ currency: String) -> some View {
        if let value { LabeledContent(title, value: money(value, currency)) }
    }

    private var messages: some View {
        content(model.messages) { messages in
            Section(L("info_messages")) {
                if messages.isEmpty {
                    Label {
                        VStack(alignment: .leading) {
                            Text(L("info_no_messages"))
                            Text(L("info_no_messages_body")).font(.footnote).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "envelope")
                    }
                }
                ForEach(messages.indices, id: \.self) { index in
                    let message = messages[index]
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(message.title.isBlank ? message.date : message.title).font(.headline)
                            if !message.title.isBlank && !message.date.isBlank {
                                Text(message.date).font(.caption).foregroundStyle(.secondary)
                            }
                            if !message.text.isBlank { Text(message.text) }
                        }
                    } icon: {
                        Image(systemName: message.unread ? "envelope.badge" : "envelope.open")
                    }
                }
            }
        }
    }
}
