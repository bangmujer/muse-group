import SwiftUI
import WebKit

// Muse Group iOS: banyak akun Muse asli dalam satu grup.
// Tiap akun = WKWebView muse.ai dengan WKWebsiteDataStore
// terpisah (sesi login sendiri). Agent dalam 1 akun berbagi
// data store akunnya, tetapi jendela chatnya sendiri.
// Pemilik akun login sendiri; aplikasi tidak melihat password.

struct Actor: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var role: String
    var kind: String          // "account" | "agent"
    var accountId: String
    var persona: String = ""
    var storeUUID: String = UUID().uuidString
}

struct GroupMessage: Identifiable, Codable {
    var id = UUID()
    var from: String
    var text: String
    var at = Date()
}

@MainActor
final class GroupStore: ObservableObject {
    @Published var actors: [Actor] = [
        Actor(id: "scout", name: "Scout", role: "Koordinator",
              kind: "account", accountId: "scout"),
        Actor(id: "agent-arsitek", name: "Arsitek",
              role: "Desain & arsitektur", kind: "agent",
              accountId: "scout",
              persona: "Fokus rancangan dan keputusan desain."),
        Actor(id: "agent-engineer", name: "Engineer",
              role: "Implementasi", kind: "agent",
              accountId: "scout",
              persona: "Fokus menulis dan memperbaiki kode."),
        Actor(id: "agent-qa", name: "QA", role: "Pengujian",
              kind: "agent", accountId: "scout",
              persona: "Fokus menguji dan mencari bug."),
    ]
    @Published var messages: [GroupMessage] = []
    @Published var status = ""
    @Published var busy = false
    var webViews: [String: WKWebView] = [:]

    init() { load() }

    func webView(for actor: Actor) -> WKWebView {
        if let existing = webViews[actor.id] { return existing }
        let account = actors.first { $0.id == actor.accountId }
            ?? actor
        let config = WKWebViewConfiguration()
        // Sesi terpisah per akun; agent berbagi sesi akunnya.
        if let uuid = UUID(uuidString: account.storeUUID) {
            config.websiteDataStore =
                WKWebsiteDataStore(forIdentifier: uuid)
        }
        let view = WKWebView(frame: .zero, configuration: config)
        view.load(URLRequest(url: URL(string: "https://muse.ai/")!))
        webViews[actor.id] = view
        return view
    }

    func addAccount(name: String, role: String) {
        let id = slug(name)
        actors.append(Actor(id: id, name: name, role: role,
                            kind: "account", accountId: id))
        save()
    }

    func addAgent(name: String, role: String, persona: String,
                  accountId: String) {
        actors.append(Actor(id: "agent-" + slug(name), name: name,
                            role: role, kind: "agent",
                            accountId: accountId, persona: persona))
        save()
    }

    func remove(_ actor: Actor) {
        actors.removeAll { $0.id == actor.id }
        webViews[actor.id] = nil
        save()
    }

    private func slug(_ name: String) -> String {
        name.lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-",
                                  options: .regularExpression)
            + "-" + String(Int(Date().timeIntervalSince1970) % 100000)
    }

    func targets(for text: String) -> [Actor] {
        let lower = " " + text.lowercased() + " "
        if lower.contains("@all") || lower.contains("@semua") {
            let withAgents = Set(actors.filter { $0.kind == "agent" }
                .map { $0.accountId })
            return actors.filter {
                $0.kind == "agent" || !withAgents.contains($0.accountId)
            }
        }
        let hit = actors.filter {
            lower.contains("@" + $0.name.lowercased())
        }
        return hit.isEmpty ? targets(for: "@all") : hit
    }

    func send(_ text: String) async {
        guard !busy, !text.isEmpty else { return }
        busy = true
        messages.append(GroupMessage(from: "Boss", text: text))
        save()
        for actor in targets(for: text) {
            await deliver(actor, from: "Boss", text: text, hop: 0)
        }
        status = "Selesai."
        busy = false
    }

    private func deliver(_ actor: Actor, from: String,
                         text: String, hop: Int) async {
        status = "Mengantar ke \(actor.name)…"
        let persona = actor.kind == "agent"
            ? "Kamu adalah agent \"\(actor.name)\" (\(actor.role)) " +
              "di dalam satu akun Muse yang sama dengan agent lain. " +
              (actor.persona.isEmpty ? "" :
                "Persona/tugasmu: \(actor.persona) ") +
              "Jawab HANYA sebagai \(actor.name).\n"
            : ""
        let relay = persona +
            "[Muse Group — dari \(from)] \(text)\n" +
            "Balas di grup; sebut @nama bila perlu membangunkan " +
            "anggota lain."
        guard let reply = await relaySend(actor, relay),
              !reply.isEmpty else { return }
        messages.append(GroupMessage(from: actor.name, text: reply))
        save()
        // Router anti-loop: teruskan @mention, maks 6 lompatan,
        // konfirmasi kosong tidak membangunkan siapa pun.
        guard hop < 6, !isEmptyConfirmation(reply) else { return }
        let mentioned = actors.filter {
            $0.id != actor.id &&
            reply.lowercased().contains("@" + $0.name.lowercased())
        }
        for target in mentioned {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await deliver(target, from: actor.name,
                          text: reply, hop: hop + 1)
        }
    }

    private func isEmptyConfirmation(_ text: String) -> Bool {
        let ok: Set<String> = ["siap", "oke", "ok", "hadir", "aman",
            "masuk", "diterima", "baik", "beres", "noted", "mantap",
            "iya", "ya"]
        let words = text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && !$0.hasPrefix("@") }
        return (1...4).contains(words.count) &&
            words.allSatisfy { ok.contains($0) }
    }

    /// Antar pesan ke chat muse.ai aktor ini, panen balasan baru.
    private func relaySend(_ actor: Actor,
                           _ text: String) async -> String? {
        let view = webView(for: actor)
        let before = await harvest(view)
        let json = (try? JSONSerialization.data(
            withJSONObject: [text]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
        _ = try? await view.evaluateJavaScript("""
            (() => {
              const input = document.querySelector(
                'textarea,[contenteditable=true]');
              if (!input) return false;
              input.focus();
              document.execCommand('selectAll', false, null);
              document.execCommand('insertText', false, \(json)[0]);
              const buttons = [...document.querySelectorAll('button')];
              const send = buttons.find(b =>
                /send|kirim/i.test(b.getAttribute('aria-label') || ''))
                || buttons[buttons.length - 1];
              if (send) send.click();
              return true;
            })()
            """)
        var last = before
        var stable = 0
        for _ in 0..<60 {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            let now = await harvest(view)
            if !now.isEmpty && now != before {
                if now == last {
                    stable += 1
                    if stable >= 2 { return now }
                } else { stable = 0; last = now }
            }
        }
        return last != before ? last : nil
    }

    private func harvest(_ view: WKWebView) async -> String {
        let result = try? await view.evaluateJavaScript("""
            (() => {
              const nodes = document.querySelectorAll(
                '[data-message-author-role="assistant"],' +
                '.assistant-message, article');
              const last = nodes[nodes.length - 1];
              return last ? last.innerText.trim() : '';
            })()
            """)
        return (result as? String) ?? ""
    }

    private func save() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(actors) {
            defaults.set(data, forKey: "actors")
        }
        if let data = try? JSONEncoder().encode(
            Array(messages.suffix(500))) {
            defaults.set(data, forKey: "messages")
        }
    }

    private func load() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: "actors"),
           let saved = try? JSONDecoder().decode(
               [Actor].self, from: data), !saved.isEmpty {
            actors = saved
        }
        if let data = defaults.data(forKey: "messages"),
           let saved = try? JSONDecoder().decode(
               [GroupMessage].self, from: data) {
            messages = saved
        }
    }
}

struct WebViewBox: UIViewRepresentable {
    let view: WKWebView
    func makeUIView(context: Context) -> WKWebView { view }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

@main
struct MuseGroupApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}
