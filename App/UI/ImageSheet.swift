import SwiftUI
import WebKit

struct ImageQuery: Identifiable {
    let text: String
    var id: String { text }
}

/// Google Images results for a dish name.
struct ImageSheet: View {
    let query: ImageQuery
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            GoogleImages(query: query.text)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(query.text)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { dismiss() }
                    }
                }
        }
    }
}

private struct GoogleImages: UIViewRepresentable {
    let query: String

    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView()
        var components = URLComponents(string: "https://www.google.com/search")!
        components.queryItems = [URLQueryItem(name: "tbm", value: "isch"), URLQueryItem(name: "q", value: query)]
        let url = components.url!
        // A stored consent choice, so the results are not hidden behind Google's cookie dialog.
        let cookies = [".google.com", ".google.cz"].compactMap { domain in
            HTTPCookie(properties: [
                .name: "SOCS",
                .value: "CAESHAgBEhJib3FfaWRlbnRpdHlmcm9udGVuZHVpc2VydmVyXzIwMjMwMzA3LjA2X3AxGgJjcyACGgYIgI_qnwY",
                .domain: domain, .path: "/", .secure: "TRUE",
            ])
        }
        let store = view.configuration.websiteDataStore.httpCookieStore
        Task { @MainActor in
            for cookie in cookies { await store.setCookie(cookie) }
            view.load(URLRequest(url: url))
        }
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
