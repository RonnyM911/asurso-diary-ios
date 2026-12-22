import SwiftUI
import WebKit

struct ASURSOLoginSheet: View {
    @Environment(\.dismiss) private var dismiss
    let baseURL: String
    let onCredentialsCaptured: (ASURSOSessionCredentials) -> Void

    @State private var statusText: String = "Войдите в АСУ РСО через Госуслуги"
    @State private var isLoading: Bool = true
    @State private var triggerManualCheck: Bool = false
    @State private var triggerReload: Bool = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    if isLoading {
                        ProgressView()
                            .scaleEffect(0.8)
                    } else {
                        Image(systemName: "lock.shield.fill")
                            .foregroundColor(.green)
                    }
                    Text(statusText)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemBackground))

                ASURSOWebViewRepresentable(
                    baseURL: baseURL,
                    statusText: $statusText,
                    isLoading: $isLoading,
                    triggerManualCheck: $triggerManualCheck,
                    triggerReload: $triggerReload,
                    onCaptured: { creds in
                        onCredentialsCaptured(creds)
                        dismiss()
                    }
                )
            }
            .navigationTitle("Вход в АСУ РСО")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        triggerReload = true
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    Button("Готово") {
                        triggerManualCheck = true
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}

private struct ASURSOWebViewRepresentable: UIViewRepresentable {
    let baseURL: String
    @Binding var statusText: String
    @Binding var isLoading: Bool
    @Binding var triggerManualCheck: Bool
    @Binding var triggerReload: Bool
    let onCaptured: (ASURSOSessionCredentials) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.preferences.javaScriptCanOpenWindowsAutomatically = true

        // Inject JS interceptor at document start to capture ASURSO `at` header from XHR/fetch/storage
        let interceptorJS = """
        (function() {
            if (window.__myDiaryHooked) return;
            window.__myDiaryHooked = true;

            function reportToken(val) {
                if (typeof val === 'string' && val.length >= 6) {
                    try {
                        window.webkit.messageHandlers.asursoAuth.postMessage({ type: 'at', token: val });
                    } catch (e) {}
                }
            }

            // 1. Intercept XMLHttpRequest.setRequestHeader('at', ...)
            const origSetHeader = XMLHttpRequest.prototype.setRequestHeader;
            XMLHttpRequest.prototype.setRequestHeader = function(name, value) {
                if (typeof name === 'string' && name.toLowerCase() === 'at') {
                    reportToken(String(value));
                }
                return origSetHeader.apply(this, arguments);
            };

            // 2. Intercept XMLHttpRequest.open for ?at= query params
            const origOpen = XMLHttpRequest.prototype.open;
            XMLHttpRequest.prototype.open = function(method, url) {
                try {
                    const u = new URL(url, window.location.origin);
                    const atParam = u.searchParams.get('at');
                    if (atParam) reportToken(atParam);
                } catch (e) {}
                return origOpen.apply(this, arguments);
            };

            // 3. Intercept fetch headers
            const origFetch = window.fetch;
            window.fetch = function(input, init) {
                try {
                    if (init && init.headers) {
                        if (init.headers instanceof Headers) {
                            const v = init.headers.get('at');
                            if (v) reportToken(v);
                        } else if (typeof init.headers === 'object') {
                            for (const k of Object.keys(init.headers)) {
                                if (k.toLowerCase() === 'at') reportToken(String(init.headers[k]));
                            }
                        }
                    }
                } catch (e) {}
                return origFetch.apply(this, arguments);
            };

            // 4. Scan sessionStorage / localStorage helper
            window.__myDiaryScanStorage = function() {
                const stores = [window.sessionStorage, window.localStorage];
                for (const st of stores) {
                    if (!st) continue;
                    for (let i = 0; i < st.length; i++) {
                        const key = st.key(i);
                        const val = st.getItem(key) || '';
                        if (key && key.toLowerCase() === 'at' && val.length >= 6) {
                            reportToken(val);
                            return val;
                        }
                        if (val.includes('"at"')) {
                            try {
                                const parsed = JSON.parse(val);
                                if (parsed && parsed.at) {
                                    reportToken(String(parsed.at));
                                    return String(parsed.at);
                                }
                            } catch (e) {}
                        }
                    }
                }
                return null;
            };
        })();
        """

        let script = WKUserScript(
            source: interceptorJS,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        config.userContentController.addUserScript(script)
        config.userContentController.add(context.coordinator, name: "asursoAuth")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        context.coordinator.webView = webView

        if let url = URL(string: baseURL) {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if triggerReload {
            DispatchQueue.main.async {
                self.triggerReload = false
                uiView.reload()
            }
        }
        if triggerManualCheck {
            DispatchQueue.main.async {
                self.triggerManualCheck = false
                context.coordinator.tryManualCapture()
            }
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "asursoAuth")
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        let parent: ASURSOWebViewRepresentable
        weak var webView: WKWebView?
        private var didCapture = false

        init(parent: ASURSOWebViewRepresentable) {
            self.parent = parent
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard !didCapture,
                  message.name == "asursoAuth",
                  let body = message.body as? [String: Any],
                  let token = body["token"] as? String,
                  !token.isEmpty else {
                return
            }
            finalizeCapture(atToken: token)
        }

        func tryManualCapture() {
            guard let webView = webView else { return }
            webView.evaluateJavaScript("window.__myDiaryScanStorage ? window.__myDiaryScanStorage() : null;") { [weak self] result, _ in
                if let token = result as? String, !token.isEmpty {
                    self?.finalizeCapture(atToken: token)
                } else {
                    DispatchQueue.main.async {
                        self?.parent.statusText = "Откройте страницу «Дневник» внутри АСУ РСО, чтобы приложение подхватило сессию."
                    }
                }
            }
        }

        private func finalizeCapture(atToken: String) {
            guard !didCapture, let webView = webView else { return }
            let targetHost = URL(string: parent.baseURL)?.host?.lowercased() ?? "asurso.ru"

            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                guard let self = self, !self.didCapture else { return }
                let relevant = cookies.filter { cookie in
                    let domain = cookie.domain.lowercased()
                    return domain.contains(targetHost) || targetHost.contains(domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")))
                }
                let cookieHeader = relevant.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")

                // Wait until we have at least one ASURSO cookie (usually ESRNSec / NSSESSIONID)
                guard !cookieHeader.isEmpty else { return }
                self.didCapture = true

                let creds = ASURSOSessionCredentials(
                    atToken: atToken,
                    cookieHeader: cookieHeader,
                    baseURL: self.parent.baseURL,
                    capturedAt: Date()
                )
                DispatchQueue.main.async {
                    self.parent.statusText = "Сессия получена! Загружаю дневник..."
                    self.parent.onCaptured(creds)
                }
            }
        }

        // MARK: - WKNavigationDelegate

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.parent.isLoading = true
                if let host = webView.url?.host {
                    self.parent.statusText = "Загрузка: \(host)..."
                }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.parent.isLoading = false
                if let host = webView.url?.host {
                    if host.contains("gosuslugi") {
                        self.parent.statusText = "Авторизация через Госуслуги..."
                    } else {
                        self.parent.statusText = "Войдите и дождитесь открытия дневника"
                    }
                }
            }
            // Also scan storage right after page finish
            webView.evaluateJavaScript("window.__myDiaryScanStorage ? window.__myDiaryScanStorage() : null;", completionHandler: nil)
        }

        // Handle target="_blank" popups (Gosuslugi sometimes opens in new tab)
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
            }
            return nil
        }
    }
}
