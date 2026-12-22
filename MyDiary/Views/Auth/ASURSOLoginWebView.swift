import SwiftUI
import WebKit

struct ASURSOLoginSheet: View {
    @Environment(\.dismiss) private var dismiss
    let baseURL: String
    let onCredentialsCaptured: (ASURSOSessionCredentials) -> Void

    @State private var statusText: String = "1. Выберите лицей № 16 (БЕЗ ДО) → 2. Откройте «Дневник»"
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

        // Intercept the REAL /webapi/student/diary request & response made by asurso.ru itself!
        // We wait until /webapi/student/diary actually returns non-empty weekDays (so we NEVER
        // close early on the org picker, "(ДО)", or main page before diary cookies & params are ready).
        let interceptorJS = """
        (function() {
            if (window.__myDiaryHooked) return;
            window.__myDiaryHooked = true;
            window.__myDiaryLatestAT = null;
            window.__myDiaryLastDiaryURL = null;
            window.__myDiaryLastDiaryJSON = null;

            function postCapture(atToken, diaryUrl, diaryJson) {
                if (!atToken || atToken.length < 6) return;
                try {
                    window.webkit.messageHandlers.asursoAuth.postMessage({
                        type: 'diaryCaptured',
                        token: String(atToken),
                        diaryUrl: diaryUrl ? String(diaryUrl) : '',
                        diaryJson: diaryJson ? String(diaryJson) : ''
                    });
                } catch (e) {}
            }

            function isDiaryDataUrl(u) {
                if (!u) return false;
                const low = u.toLowerCase();
                return low.includes('/webapi/student/diary') &&
                       !low.includes('/diary/init') &&
                       !low.includes('/diary/assigns') &&
                       !low.includes('/diary/pastmandatory') &&
                       !low.includes('/diary/get-attachments');
            }

            const origOpen = XMLHttpRequest.prototype.open;
            XMLHttpRequest.prototype.open = function(method, url) {
                try {
                    this.__myDiaryUrl = new URL(String(url || ''), window.location.origin).href;
                    const u = new URL(this.__myDiaryUrl);
                    const atParam = u.searchParams.get('at');
                    if (atParam && atParam.length >= 6) {
                        window.__myDiaryLatestAT = atParam;
                    }
                } catch (e) {
                    this.__myDiaryUrl = String(url || '');
                }
                return origOpen.apply(this, arguments);
            };

            const origSetHeader = XMLHttpRequest.prototype.setRequestHeader;
            XMLHttpRequest.prototype.setRequestHeader = function(name, value) {
                if (typeof name === 'string' && name.toLowerCase() === 'at') {
                    const v = String(value || '');
                    if (v.length >= 6) {
                        window.__myDiaryLatestAT = v;
                        this.__myDiaryAT = v;
                    }
                }
                return origSetHeader.apply(this, arguments);
            };

            const origSend = XMLHttpRequest.prototype.send;
            XMLHttpRequest.prototype.send = function() {
                const xhr = this;
                if (isDiaryDataUrl(xhr.__myDiaryUrl)) {
                    xhr.addEventListener('load', function() {
                        try {
                            const txt = xhr.responseText || '';
                            window.__myDiaryLastDiaryURL = xhr.__myDiaryUrl;
                            window.__myDiaryLastDiaryJSON = txt;
                            const tok = xhr.__myDiaryAT || window.__myDiaryLatestAT || '';
                            if (txt.includes('"weekDays"')) {
                                const parsed = JSON.parse(txt);
                                if (parsed && Array.isArray(parsed.weekDays) && parsed.weekDays.length > 0) {
                                    postCapture(tok, xhr.__myDiaryUrl, txt);
                                }
                            }
                        } catch (e) {}
                    });
                }
                return origSend.apply(this, arguments);
            };

            const origFetch = window.fetch;
            window.fetch = function(input, init) {
                const reqUrl = typeof input === 'string' ? input : (input && input.url ? input.url : '');
                let fullUrl = reqUrl;
                try { fullUrl = new URL(reqUrl, window.location.origin).href; } catch (e) {}
                let reqAT = null;
                try {
                    if (init && init.headers) {
                        if (init.headers instanceof Headers) {
                            reqAT = init.headers.get('at');
                        } else if (typeof init.headers === 'object') {
                            for (const k of Object.keys(init.headers)) {
                                if (k.toLowerCase() === 'at') reqAT = String(init.headers[k]);
                            }
                        }
                    }
                    if (reqAT && reqAT.length >= 6) window.__myDiaryLatestAT = reqAT;
                } catch (e) {}

                const p = origFetch.apply(this, arguments);
                if (isDiaryDataUrl(fullUrl)) {
                    p.then(resp => {
                        try {
                            resp.clone().text().then(txt => {
                                window.__myDiaryLastDiaryURL = fullUrl;
                                window.__myDiaryLastDiaryJSON = txt;
                                const tok = reqAT || window.__myDiaryLatestAT || '';
                                const parsed = JSON.parse(txt);
                                if (parsed && Array.isArray(parsed.weekDays) && parsed.weekDays.length > 0) {
                                    postCapture(tok, fullUrl, txt);
                                }
                            }).catch(() => {});
                        } catch (e) {}
                    }).catch(() => {});
                }
                return p;
            };

            window.__myDiaryManualCapture = function() {
                let tok = window.__myDiaryLatestAT;
                if (!tok) {
                    const stores = [window.sessionStorage, window.localStorage];
                    for (const st of stores) {
                        if (!st) continue;
                        for (let i = 0; i < st.length; i++) {
                            const key = st.key(i);
                            const val = st.getItem(key) || '';
                            if (key && (key.toLowerCase() === 'at' || key === 'netcity.access-token') && val.length >= 6) { tok = val; break; }
                            if (val.includes('"at"')) {
                                try {
                                    const parsed = JSON.parse(val);
                                    if (parsed && parsed.at) { tok = String(parsed.at); break; }
                                } catch (e) {}
                            }
                        }
                        if (tok) break;
                    }
                }
                if (tok) {
                    postCapture(tok, window.__myDiaryLastDiaryURL || '', window.__myDiaryLastDiaryJSON || '');
                    return tok;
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

        // Clear only asurso.ru cookies so user can cleanly select the school (NOT "(ДО)")
        let targetHost = URL(string: baseURL)?.host?.lowercased() ?? "asurso.ru"
        config.websiteDataStore.httpCookieStore.getAllCookies { cookies in
            let group = DispatchGroup()
            for cookie in cookies where cookie.domain.lowercased().contains(targetHost) {
                group.enter()
                config.websiteDataStore.httpCookieStore.delete(cookie) {
                    group.leave()
                }
            }
            group.notify(queue: .main) {
                if let url = URL(string: baseURL) {
                    webView.load(URLRequest(url: url))
                }
            }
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
            let diaryUrl = body["diaryUrl"] as? String
            let diaryJson = body["diaryJson"] as? String
            finalizeCapture(
                atToken: token,
                diaryUrl: (diaryUrl?.isEmpty == false) ? diaryUrl : nil,
                diaryJson: (diaryJson?.isEmpty == false) ? diaryJson : nil
            )
        }

        func tryManualCapture() {
            guard let webView = webView else { return }
            webView.evaluateJavaScript("window.__myDiaryManualCapture ? window.__myDiaryManualCapture() : null;") { [weak self] result, _ in
                if result == nil {
                    DispatchQueue.main.async {
                        self?.parent.statusText = "Откройте «Дневник» внутри АСУ РСО, чтобы загрузились уроки, затем нажмите «Готово»."
                    }
                }
            }
        }

        private func finalizeCapture(atToken: String, diaryUrl: String?, diaryJson: String?) {
            guard !didCapture, let webView = webView else { return }
            let targetHost = URL(string: parent.baseURL)?.host?.lowercased() ?? "asurso.ru"

            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                guard let self = self, !self.didCapture else { return }
                let relevant = cookies.filter { cookie in
                    let domain = cookie.domain.lowercased()
                    return domain.contains(targetHost) || targetHost.contains(domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")))
                }
                let cookieHeader = relevant.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")

                guard !cookieHeader.isEmpty else { return }
                self.didCapture = true

                let safeJson: String? = {
                    guard let j = diaryJson, j.utf8.count < 40_000 else { return nil }
                    return j
                }()

                let creds = ASURSOSessionCredentials(
                    atToken: atToken,
                    cookieHeader: cookieHeader,
                    baseURL: self.parent.baseURL,
                    capturedAt: Date(),
                    capturedDiaryURL: diaryUrl,
                    capturedDiaryJSON: safeJson
                )
                DispatchQueue.main.async {
                    self.parent.statusText = "Дневник найден! Загружаю оценки..."
                    self.parent.onCaptured(creds)
                }
            }
        }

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
                let urlStr = (webView.url?.absoluteString ?? "").lowercased()
                if urlStr.contains("gosuslugi") {
                    self.parent.statusText = "Войдите через Госуслуги..."
                } else if urlStr.contains("/app/diary/") || urlStr.contains("/studentdiary") {
                    self.parent.statusText = "Жду загрузки уроков дневника..."
                } else if urlStr.contains("/angular/school/") || urlStr.contains("/app/") {
                    self.parent.statusText = "Откройте вкладку «Дневник» в меню сайта!"
                } else {
                    self.parent.statusText = "1. Выберите лицей № 16 (БЕЗ ДО) → 2. Откройте «Дневник»"
                }
            }
        }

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
