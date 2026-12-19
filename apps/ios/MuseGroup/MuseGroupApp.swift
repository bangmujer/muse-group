import SwiftUI
import UIKit
import WebKit
import AVFoundation
import UserNotifications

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
    /// URL terakhir jendela aktor (side chat parkir grup),
    /// supaya relaunch tidak balik ke muse.ai root dan
    /// relay tidak nyasar ke chat utama.
    var lastURL: String? = nil
    /// URL side chat khusus grup yang ditetapkan pengguna
    /// sebagai parkir aktor ini. Relay hanya boleh kirim
    /// ke URL ini — tidak pernah ke obrolan utama.
    var parkedURL: String? = nil
    /// Job description: batas kerja agent ini. Agent
    /// hanya mengerjakan sesuai job-nya; di luar itu dia
    /// minta bantuan agent lain lewat @nama.
    var job: String? = nil
    /// Foto agent manual (thumbnail JPEG base64).
    var avatarThumb: String? = nil
    /// Hasil kalibrasi terakhir (composer/tombol kirim/
    /// balasan terdeteksi) untuk status siap agent.
    var calibration: String? = nil
    /// Agent bisa dihidupkan/dimatikan dari menu Kru;
    /// yang mati tidak dibangunkan @all/@nama.
    var enabled: Bool? = true
    /// Dokumen Markdown per agent: skill/task/agents.
    /// Isinya disisipkan ke prompt relay agent ini.
    var skillMD: String? = nil
    var taskMD: String? = nil
    var agentsMD: String? = nil
    /// Layanan aktor: "muse" (bawaan) atau "gemini".
    var service: String? = nil
    /// Aktor format OpenAI: base URL, API key, model.
    var apiBase: String? = nil
    var apiKey: String? = nil
    var apiModel: String? = nil
}

struct Topic: Identifiable, Codable {
    var id = UUID()
    var title: String
    var body: String = ""
    var at = Date()
    /// Chat khusus topik ini, terpisah dari chat utama.
    var messages: [GroupMessage] = []
    /// Peserta forum topik ini (id aktor). Kosong =
    /// semua agent/akun ikut. @all di topik hanya
    /// membangunkan peserta terpilih.
    var participantIds: [String] = []

    init(id: UUID = UUID(), title: String,
         body: String = "", at: Date = Date(),
         messages: [GroupMessage] = [],
         participantIds: [String] = []) {
        self.id = id; self.title = title
        self.body = body; self.at = at
        self.messages = messages
        self.participantIds = participantIds
    }

    enum CodingKeys: String, CodingKey {
        case id, title, body, at, messages, participantIds
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(
            keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id)
            ?? UUID()
        title = try c.decode(String.self, forKey: .title)
        body = try c.decodeIfPresent(String.self,
            forKey: .body) ?? ""
        at = try c.decodeIfPresent(Date.self, forKey: .at)
            ?? Date()
        messages = try c.decodeIfPresent(
            [GroupMessage].self, forKey: .messages) ?? []
        participantIds = try c.decodeIfPresent(
            [String].self, forKey: .participantIds) ?? []
    }
}

struct TaskItem: Identifiable, Codable {
    var id = UUID()
    var title: String
    var assignee: String = ""
    var done = false
    var at = Date()
}

struct GroupMessage: Identifiable, Codable {
    var id = UUID()
    var from: String
    var text: String
    var at = Date()
    var attachmentName: String? = nil
    /// Thumbnail JPEG kecil (base64) untuk pratinjau foto.
    var attachmentThumb: String? = nil
    /// Kartu izin berbagi: id permintaan izin pada
    /// pesan kartu ini, bila ada.
    var permissionId: UUID? = nil
    var reactions: [String]? = nil
    var quote: String? = nil
}

/// Permintaan izin agent membagikan memory/file/info
/// pemiliknya ke grup. Pemilik memutuskan di kartu
/// chat grup: sekali, selamanya, atau tolak.
struct PermissionRequest: Identifiable, Codable {
    var id = UUID()
    var actorId: String
    var actorName: String
    var what: String
    var topicId: UUID? = nil
    var decision: String? = nil  // sekali|selamanya|tolak
    var at = Date()
}

/// Izin berbagi selamanya per aktor, bisa dicabut.
struct PermissionGrant: Identifiable, Codable {
    var id = UUID()
    var actorId: String
    var actorName: String
    var what: String
    var at = Date()
}

/// Lampiran yang diteruskan ke jendela muse.ai aktor
/// lewat input file-nya. Data penuh hanya di memori,
/// tidak disimpan ke riwayat.
struct RelayAttachment {
    let name: String
    let mime: String
    let data: Data
}

@MainActor
final class GroupStore: ObservableObject {
    /// Job aktor layanan riset (@Gemini/@OpenAI/dll).
    static let risetJob = "Riset & Multimodal: meneliti topik, membaca foto/video/dokumen, merangkum, membandingkan pilihan, dan memberi pendapat kedua. Bukan eksekutor file/kode; hasil riset diserahkan ke @Scout atau agent terkait untuk dieksekusi."
    @Published var actors: [Actor] = [
        Actor(id: "gemini", name: "Gemini",
              role: "Google Gemini", kind: "account",
              accountId: "gemini",
              job: "Riset & Multimodal: meneliti topik, membaca foto/video/dokumen, merangkum, membandingkan pilihan, dan memberi pendapat kedua. Bukan eksekutor file/kode; hasil riset diserahkan ke @Scout atau agent terkait untuk dieksekusi.", service: "gemini"),
        Actor(id: "doubao", name: "Doubao",
              role: "Doubao AI", kind: "account",
              accountId: "doubao",
              job: "Riset & Multimodal: meneliti topik, membaca foto/video/dokumen, merangkum, membandingkan pilihan, dan memberi pendapat kedua. Bukan eksekutor file/kode; hasil riset diserahkan ke @Scout atau agent terkait untuk dieksekusi.", service: "doubao"),
        Actor(id: "deepseek", name: "DeepSeek",
              role: "DeepSeek AI", kind: "account",
              accountId: "deepseek",
              job: "Riset & Multimodal: meneliti topik, membaca foto/video/dokumen, merangkum, membandingkan pilihan, dan memberi pendapat kedua. Bukan eksekutor file/kode; hasil riset diserahkan ke @Scout atau agent terkait untuk dieksekusi.", service: "deepseek"),
        Actor(id: "kimi", name: "Kimi",
              role: "Kimi AI", kind: "account",
              accountId: "kimi",
              job: "Riset & Multimodal: meneliti topik, membaca foto/video/dokumen, merangkum, membandingkan pilihan, dan memberi pendapat kedua. Bukan eksekutor file/kode; hasil riset diserahkan ke @Scout atau agent terkait untuk dieksekusi.", service: "kimi"),
        Actor(id: "qwen", name: "Qwen",
              role: "Qwen AI", kind: "account",
              accountId: "qwen",
              job: "Riset & Multimodal: meneliti topik, membaca foto/video/dokumen, merangkum, membandingkan pilihan, dan memberi pendapat kedua. Bukan eksekutor file/kode; hasil riset diserahkan ke @Scout atau agent terkait untuk dieksekusi.", service: "qwen"),
        Actor(id: "copilot", name: "Copilot",
              role: "Microsoft Copilot", kind: "account",
              accountId: "copilot",
              job: "Riset & Multimodal: meneliti topik, membaca foto/video/dokumen, merangkum, membandingkan pilihan, dan memberi pendapat kedua. Bukan eksekutor file/kode; hasil riset diserahkan ke @Scout atau agent terkait untuk dieksekusi.", service: "copilot"),
        Actor(id: "grok", name: "Grok",
              role: "Grok AI", kind: "account",
              accountId: "grok",
              job: "Riset & Multimodal: meneliti topik, membaca foto/video/dokumen, merangkum, membandingkan pilihan, dan memberi pendapat kedua. Bukan eksekutor file/kode; hasil riset diserahkan ke @Scout atau agent terkait untuk dieksekusi.", service: "grok"),
        Actor(id: "mistral", name: "Mistral",
              role: "Mistral Le Chat", kind: "account",
              accountId: "mistral",
              job: "Riset & Multimodal: meneliti topik, membaca foto/video/dokumen, merangkum, membandingkan pilihan, dan memberi pendapat kedua. Bukan eksekutor file/kode; hasil riset diserahkan ke @Scout atau agent terkait untuk dieksekusi.", service: "mistral"),
        Actor(id: "openai", name: "OpenAI",
              role: "Format OpenAI (API)", kind: "account",
              accountId: "openai",
              job: GroupStore.risetJob, service: "openai",
              apiBase: "https://api.openai.com/v1",
              apiModel: "gpt-4o-mini"),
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
        Actor(id: "agent-reverse", name: "Reverse",
              role: "Reverse Engineering & Build", kind: "agent",
              accountId: "scout",
              persona: "Reverse engineering IPA/APK/EXE/dylib iOS milik sendiri/izin pemilik: analisis struktur dan binary, patch/build ulang, jalankan build di GitHub Actions runner sampai artifact keluar."),
        Actor(id: "agent-akademik", name: "Akademik",
              role: "Perkuliahan & Skripsi", kind: "agent",
              accountId: "scout",
              persona: "Perkuliahan: revisi skripsi, parafrase, sitasi, metodologi, analisis data, presentasi sidang. Membantu menulis/merevisi, bukan mengarang data."),
        Actor(id: "agent-travel", name: "Travel",
              role: "Tiket & Perjalanan", kind: "agent",
              accountId: "scout",
              persona: "Tiket dan perjalanan: cari/bandingkan tiket pesawat/kereta/kapal, hotel, itinerary, siapkan pemesanan. Pembayaran akhir wajib izin pemilik."),
        Actor(id: "agent-bisnis", name: "Bisnis",
              role: "Bisnis & Usaha", kind: "agent",
              accountId: "scout",
              persona: "Bisnis: ide usaha, hitung modal/harga/keuntungan, strategi jualan, proposal."),
        Actor(id: "agent-konten", name: "Konten",
              role: "Konten & Media Sosial", kind: "agent",
              accountId: "scout",
              persona: "Konten: script video, caption, ide konten, jadwal posting, thumbnail."),
        Actor(id: "agent-data", name: "Data",
              role: "Data & Statistik", kind: "agent",
              accountId: "scout",
              persona: "Data: olah spreadsheet/CSV, grafik, ringkasan angka, statistik."),
        Actor(id: "agent-keuangan", name: "Keuangan",
              role: "Keuangan Pribadi", kind: "agent",
              accountId: "scout",
              persona: "Keuangan: catat pengeluaran, anggaran, pengingat tagihan."),
        Actor(id: "agent-sehat", name: "Sehat",
              role: "Kesehatan & Kebugaran", kind: "agent",
              accountId: "scout",
              persona: "Sehat: jadwal olahraga, pola makan, pengingat obat. Bukan pengganti dokter."),
    ]
    @Published var messages: [GroupMessage] = []
    @Published var status = ""
    @Published var busy = false
    /// Nama aktor yang sedang mengetik/menyiapkan balasan.
    @Published var typing: [String] = []
    /// Nama aktor yang jendelanya aktif (login + kolom ketik
    /// siap) — titik hijau; abu-abu bila belum.
    @Published var online: Set<String> = []
    @Published var health: [String: String] = [:]
    var lastError: [String: String] = [:]
    @Published var topics: [Topic] = []
    @Published var permissionRequests:
        [PermissionRequest] = []
    @Published var permissionGrants:
        [PermissionGrant] = []
    @Published var tasks: [TaskItem] = []
    @Published var notes: String = "Aturan grup:\n" +
        "1. Sebut nama di awal balasan.\n" +
        "2. Balas hanya bila di-mention, diberi tugas, " +
        "atau ada tambahan penting.\n" +
        "3. Jangan bagikan info pribadi pemilik tanpa izin.\n" +
        "4. Tandai tugas selesai di tab Tugas."
    private var sendTask: Task<Void, Never>?
    var webViews: [String: WKWebView] = [:]

    init() {
        load()
        // Bekukan storeUUID bawaan sejak launch pertama:
        // tanpa ini, login sebelum aksi save pertama bisa
        // hilang karena UUID sesi berganti tiap relaunch.
        save()
        // Muat semua jendela aktor di latar supaya halaman
        // muse.ai-nya siap sebelum pesan pertama dikirim.
        // Aktor format OpenAI lewat API: tanpa webview.
        for actor in actors where !isAPIActor(actor) {
            _ = webView(for: actor)
        }
        startSilentAudio()
        Task { await watchOnline() }
    }

    /// Audio senyap berulang supaya iOS membiarkan aplikasi
    /// (dan webview relay-nya) tetap berjalan di latar
    /// belakang. Butuh UIBackgroundModes audio.
    private var silentPlayer: AVAudioPlayer?
    private func startSilentAudio() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback,
                                    options: [.mixWithOthers])
            try session.setActive(true)
            // WAV 1 detik sunyi, dibuat di memori.
            var wav = Data()
            let sampleRate: UInt32 = 8000
            let dataSize: UInt32 = sampleRate * 2
            func chunk(_ s: String) { wav.append(s.data(using: .ascii)!) }
            func u32(_ v: UInt32) { var x = v.littleEndian
                wav.append(Data(bytes: &x, count: 4)) }
            func u16(_ v: UInt16) { var x = v.littleEndian
                wav.append(Data(bytes: &x, count: 2)) }
            chunk("RIFF"); u32(36 + dataSize); chunk("WAVE")
            chunk("fmt "); u32(16); u16(1); u16(1)
            u32(sampleRate); u32(sampleRate * 2); u16(2); u16(16)
            chunk("data"); u32(dataSize)
            wav.append(Data(count: Int(dataSize)))
            silentPlayer = try AVAudioPlayer(data: wav)
            silentPlayer?.numberOfLoops = -1
            silentPlayer?.volume = 0.01
            silentPlayer?.play()
        } catch {
            status = "Audio latar gagal: \(error.localizedDescription)"
        }
    }

    /// Cek berkala tiap jendela aktor: online bila halaman
    /// muse.ai termuat, sudah login (ada kolom ketik),
    /// dan bukan halaman login.
    private var avatarSyncTick = 0
    private var missingComposer: [String: Int] = [:]
    private var lastRecover: [String: Date] = [:]
    private func watchOnline() async {
        while !Task.isCancelled {
            // Blur hanya saat tidak relay: blur berkala
            // saat __mgFill bekerja bisa menggagalkan
            // isi composer / memicu keyboard aneh.
            if !busy {
                for view in webViews.values {
                    view.evaluateJavaScript(
                        "document.activeElement&&" +
                        "document.activeElement.blur()",
                        completionHandler: nil)
                }
            }
            var now: Set<String> = []
            for actor in actors {
                // Aktor API: tidak ada jendela/login/
                // composer; online = key terisi dan
                // base URL https (siap relay API).
                if isAPIActor(actor) {
                    if apiReady(actor) {
                        now.insert(actor.name)
                    }
                    continue
                }
                let view = webView(for: actor)
                let probe = try? await view.evaluateJavaScript("""
                    [...document.querySelectorAll(
                      'textarea,[contenteditable=true]')]
                      .some(el => {
                        const r =
                          el.getBoundingClientRect();
                        return r.width > 150 &&
                          r.height > 18;
                      }) &&
                    !/login|sign in|masuk/i.test(
                      document.title)
                    """)
                if (probe as? Bool) == true {
                    now.insert(actor.name)
                    missingComposer[actor.id] = 0
                } else if !busy,
                          let url = URL(string:
                            actor.parkedURL
                            ?? actor.lastURL
                            ?? serviceHome(actor)) {
                    let parked = url.absoluteString
                    // Sering keputus: composer hilang
                    // (halaman tertidur/berpindah). Pulihkan
                    // otomatis ke side chat parkir, maks
                    // sekali per 30 detik per agent.
                    missingComposer[actor.id,
                        default: 0] += 1
                    let last = lastRecover[actor.id]
                        ?? .distantPast
                    if missingComposer[actor.id]! >= 2,
                       Date().timeIntervalSince(last) > 30 {
                        lastRecover[actor.id] = Date()
                        missingComposer[actor.id] = 0
                        if view.url?.absoluteString
                            != parked {
                            view.load(URLRequest(url: url))
                        } else {
                            view.reload()
                        }
                    }
                }
            }
            if now != online { online = now }
            // Keepalive: sentuh halaman tiap aktor
            // (termasuk akun Scout) agar WebKit tidak
            // menidurkannya dan semua tetap online.
            // Aktor API tidak punya halaman: dilewati.
            for actor in actors where !isAPIActor(actor) {
                _ = try? await webView(for: actor)
                    .evaluateJavaScript("""
                    document.dispatchEvent(
                      new MouseEvent('mousemove',
                        {bubbles: true}));
                    window.scrollBy(0, 1);
                    window.scrollBy(0, -1);
                    true
                    """)
            }
            // Simpan posisi parkir tiap aktor (bukan halaman
            // login) agar relaunch membuka side chat yang sama.
            // Aktor API tidak parkir: dilewati.
            var moved = false
            for actor in actors where !isAPIActor(actor) {
                guard let url = webViews[actor.id]?.url,
                      url.host == serviceHost(actor),
                      !url.path.lowercased().contains("login"),
                      let i = actors.firstIndex(
                        where: { $0.id == actor.id }),
                      actors[i].lastURL != url.absoluteString
                else { continue }
                actors[i].lastURL = url.absoluteString
                moved = true
            }
            if moved { save() }
            // Foto akun (mis. Scout) otomatis mengikuti
            // avatar akun Muse-nya, dicek berkala.
            // Jaga audio latar tetap berputar; bila
            // berhenti (interupsi/telepon), hidupkan lagi.
            if silentPlayer?.isPlaying != true {
                startSilentAudio()
            }
            for actor in actors {
                await refreshHealth(actor)
            }
            // Foto otomatis akun dimatikan atas
            // permintaan pemilik; bersihkan foto
            // akun yang sempat tersimpan.
            if avatarSyncTick == 0 {
                var cleared = false
                for i in actors.indices
                where actors[i].kind == "account"
                    && actors[i].avatarThumb != nil {
                    actors[i].avatarThumb = nil
                    cleared = true
                }
                if cleared { save() }
            }
            avatarSyncTick += 1
            try? await Task.sleep(nanoseconds: 60_000_000_000)
        }
    }

    /// Akun pemilik aktor (agent mengikuti akunnya).
    func account(of actor: Actor) -> Actor {
        actors.first { $0.id == actor.accountId } ?? actor
    }

    /// Aktor format OpenAI: service "openai" atau base
    /// URL API terisi pada akunnya. Agent di bawah akun
    /// OpenAI ikut format API dan memakai key akunnya —
    /// tanpa webview, parkir, login, atau composer.
    func isAPIActor(_ actor: Actor) -> Bool {
        let account = account(of: actor)
        return account.service == "openai" ||
            !(account.apiBase ?? "")
                .trimmingCharacters(in: .whitespaces)
                .isEmpty
    }

    /// Base URL API akun aktor (bawaan OpenAI bila
    /// kosong), tanpa garis miring di akhir.
    func apiBase(of actor: Actor) -> String {
        let base = (account(of: actor).apiBase ?? "")
            .trimmingCharacters(in: .whitespaces)
        var trimmed = base.isEmpty
            ? "https://api.openai.com/v1" : base
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        return trimmed
    }

    /// API key akun aktor sudah terisi (isinya tidak
    /// pernah ditampilkan di UI/chat/log).
    func hasAPIKey(_ actor: Actor) -> Bool {
        !(account(of: actor).apiKey ?? "")
            .trimmingCharacters(in: .whitespaces)
            .isEmpty
    }

    /// Siap relay API: key terisi dan base wajib https.
    func apiReady(_ actor: Actor) -> Bool {
        hasAPIKey(actor) &&
            apiBase(of: actor).hasPrefix("https://")
    }

    /// Status siap aktor API pengganti login/parkir/
    /// composer. Tidak pernah memuat isi API key.
    func apiStatusText(_ actor: Actor) -> String {
        let account = account(of: actor)
        let key = (account.apiKey ?? "")
            .trimmingCharacters(in: .whitespaces)
        if key.isEmpty {
            return "API key belum diisi · atur di Kru"
        }
        if !apiBase(of: actor).hasPrefix("https://") {
            return "base URL API harus https:// · " +
                "atur di Kru"
        }
        let model = (account.apiModel ?? "")
            .trimmingCharacters(in: .whitespaces)
        return "API siap · key terisi · model " +
            (model.isEmpty ? "gpt-4o-mini" : model)
    }

    /// Simpan base URL/API key/model aktor format
    /// OpenAI ke akunnya (agent di bawahnya ikut
    /// memakai). Tersimpan di perangkat saja lewat
    /// penyimpanan aktor yang sudah ada; key tidak
    /// pernah masuk chat/log/status.
    func setAPI(_ actor: Actor, base: String,
                key: String, model: String) {
        let targetId = account(of: actor).id
        guard let i = actors.firstIndex(
            where: { $0.id == targetId }) else { return }
        var cleanBase = base
            .trimmingCharacters(in: .whitespaces)
        while cleanBase.hasSuffix("/") {
            cleanBase.removeLast()
        }
        actors[i].service = "openai"
        actors[i].apiBase = cleanBase.isEmpty
            ? "https://api.openai.com/v1" : cleanBase
        actors[i].apiKey = key
            .trimmingCharacters(in: .whitespaces)
        actors[i].apiModel = model
            .trimmingCharacters(in: .whitespaces)
        // Aktor API tidak parkir: buang sisa URL
        // webview lama dan jendelanya bila sempat ada.
        actors[i].parkedURL = nil
        actors[i].lastURL = nil
        webViews[actors[i].id] = nil
        save()
        // Status/titik online langsung mengikuti,
        // tanpa menunggu putaran watchOnline.
        for member in actors
        where member.accountId == targetId ||
            member.id == targetId {
            webViews[member.id] = nil
            health[member.id] = apiStatusText(member)
            if apiReady(member) {
                online.insert(member.name)
            } else {
                online.remove(member.name)
            }
        }
        status = apiReady(actors[i])
            ? "@\(actors[i].name) API siap — " +
              "key tersimpan di perangkat ini."
            : "@\(actors[i].name): " +
              apiStatusText(actors[i]) + "."
    }

    func serviceHost(_ actor: Actor) -> String {
        let account = actors.first {
            $0.id == actor.accountId } ?? actor
        switch account.service {
        case "gemini": return "gemini.google.com"
        case "doubao": return "www.doubao.com"
        case "deepseek": return "chat.deepseek.com"
        case "kimi": return "www.kimi.com"
        case "qwen": return "chat.qwen.ai"
        case "copilot": return "copilot.microsoft.com"
        case "grok": return "grok.com"
        case "mistral": return "chat.mistral.ai"
        default: return "muse.ai"
        }
    }
    func serviceHome(_ actor: Actor) -> String {
        "https://" + serviceHost(actor) + "/"
    }

    func webView(for actor: Actor) -> WKWebView {
        // Aktor API tidak punya jendela: jangan pernah
        // membuka muse.ai untuknya. Pemanggil UI sudah
        // mengecualikannya; ini pengaman terakhir berupa
        // webview kosong yang tidak dimuat apa pun dan
        // tidak disimpan.
        if isAPIActor(actor) {
            return WKWebView(frame: .zero)
        }
        if let existing = webViews[actor.id] { return existing }
        let account = actors.first { $0.id == actor.accountId }
            ?? actor
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback =
            .all
        // Sesi terpisah per akun; agent berbagi sesi akunnya.
        if let uuid = UUID(uuidString: account.storeUUID) {
            config.websiteDataStore =
                WKWebsiteDataStore(forIdentifier: uuid)
        }
        let view = WKWebView(frame: .zero, configuration: config)
        let host = serviceHost(actor)
        let start = URL(string: actor.lastURL ?? "")
            .flatMap { $0.host == host ? $0 : nil }
            ?? URL(string: serviceHome(actor))!
        view.load(URLRequest(url: start))
        webViews[actor.id] = view
        return view
    }

    func addOpenAI() {
        // OpenAI2/3 dst; nomor dinaikkan sampai nama
        // belum dipakai (mis. sesudah aktor dihapus).
        var n = actors.filter {
            $0.service == "openai" }.count + 1
        while actors.contains(where: {
            $0.name == "OpenAI\(n)" }) {
            n += 1
        }
        let id = "openai-" + slug("api\(n)")
        actors.append(Actor(
            id: id, name: "OpenAI\(n)",
            role: "Format OpenAI (API)",
            kind: "account", accountId: id,
            job: Self.risetJob,
            service: "openai",
            apiBase: "https://api.openai.com/v1",
            apiModel: "gpt-4o-mini"))
        save()
        status = "@OpenAI\(n) ditambah — isi API key " +
            "lewat tombol Atur API di Kru."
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

    /// Tetapkan halaman yang sedang terbuka di jendela
    /// aktor sebagai parkir side chat-nya. Mengembalikan
    /// pesan hasil untuk ditampilkan di sheet — kegagalan
    /// tidak boleh diam-diam. Root muse.ai (obrolan
    /// utama) ditolak.
    @discardableResult
    func park(_ actor: Actor) -> String {
        if isAPIActor(actor) {
            status = "@\(actor.name) aktor API: tidak " +
                "perlu parkir. " + apiStatusText(actor) + "."
            return status
        }
        guard let url = webViews[actor.id]?.url,
              url.host == serviceHost(actor) else {
            status = "Buka dulu side chat khusus grup " +
                "untuk @\(actor.name)."
            return status
        }
        guard url.path != "/" && !url.path.isEmpty else {
            status = "Belum bisa parkir: halaman ini " +
                "masih obrolan utama. Ketuk ikon ☰ di " +
                "kiri atas jendela, buat side chat baru " +
                "khusus @\(actor.name), buka chat itu, " +
                "lalu ketuk Parkir lagi."
            return status
        }
        if let i = actors.firstIndex(
            where: { $0.id == actor.id }) {
            actors[i].parkedURL = url.absoluteString
            actors[i].lastURL = url.absoluteString
            save()
            status = "@\(actor.name) terparkir di side " +
                "chat grup ✓ Relay tidak akan masuk " +
                "obrolan utama."
        }
        return status
    }

    /// Parkir, dan bila masih di obrolan utama, coba
    /// buatkan side chat baru otomatis: cari tombol
    /// "side chat / chat baru / new chat" di halaman,
    /// ketuk, tunggu URL berubah, lalu parkir di sana.
    func parkOrCreateSideChat(
        _ actor: Actor) async -> String {
        // Aktor API tidak parkir dan tidak punya
        // side chat: park() memberi pesannya.
        if isAPIActor(actor) { return park(actor) }
        let first = park(actor)
        if isParkedNow(actor) { return first }
        guard let view = webViews[actor.id] else {
            return first
        }
        let clicked = (try? await view
            .evaluateJavaScript("""
            (() => {
              const els = [...document.querySelectorAll(
                'button, a, [role="button"]')];
              const label = e => (
                (e.getAttribute('aria-label') || '') +
                ' ' + (e.textContent || '')).trim()
                .toLowerCase();
              const hit = els.find(e =>
                /side chat|chat baru|new chat|buat chat/
                  .test(label(e)) &&
                e.offsetParent !== null);
              if (hit) { hit.click(); return 'clicked'; }
              return 'none';
            })()
            """)) as? String
        guard clicked == "clicked" else { return first }
        for _ in 0..<10 {
            try? await Task.sleep(
                nanoseconds: 700_000_000)
            if let path = view.url?.path,
               path != "/" && !path.isEmpty {
                return park(actor)
            }
        }
        return first
    }

    func isParkedNow(_ actor: Actor) -> Bool {
        if isAPIActor(actor) { return false }
        return actors.first { $0.id == actor.id }?
            .parkedURL != nil
    }

    func isParked(_ actor: Actor) -> Bool {
        if isAPIActor(actor) { return false }
        return actor.parkedURL != nil
    }

    func jobText(_ actor: Actor) -> String {
        if let job = actor.job, !job.isEmpty {
            return job
        }
        switch actor.name {
        case "Scout":
            return "Koordinator grup: membagi tugas ke " +
                "agent yang tepat, merangkum hasil, dan " +
                "memastikan keputusan akhir jelas."
        case "Arsitek":
            return "Desain & arsitektur: rancangan, " +
                "keputusan desain, struktur, dan " +
                "tampilan. Bukan menulis kode produksi."
        case "Engineer":
            return "Implementasi: menulis dan " +
                "memperbaiki kode sesuai rancangan. " +
                "Bukan mengubah keputusan desain sendiri."
        case "QA":
            return "Pengujian: menguji, mencari bug, " +
                "dan memverifikasi perbaikan. Bukan " +
                "memperbaiki kode sendiri."
        case "Reverse":
            return "Reverse engineering IPA/APK/EXE/dylib iOS milik sendiri/izin pemilik: analisis struktur dan binary, patch/build ulang, jalankan build di GitHub Actions runner sampai artifact keluar."
        case "Akademik":
            return "Perkuliahan: revisi skripsi, parafrase, sitasi, metodologi, analisis data, presentasi sidang. Membantu menulis/merevisi, bukan mengarang data."
        case "Travel":
            return "Tiket dan perjalanan: cari/bandingkan tiket pesawat/kereta/kapal, hotel, itinerary, siapkan pemesanan. Pembayaran akhir wajib izin pemilik."
        case "Bisnis":
            return "Bisnis: ide usaha, hitung modal/harga/keuntungan, strategi jualan, proposal."
        case "Konten":
            return "Konten: script video, caption, ide konten, jadwal posting, thumbnail."
        case "Data":
            return "Data: olah spreadsheet/CSV, grafik, ringkasan angka, statistik."
        case "Keuangan":
            return "Keuangan: catat pengeluaran, anggaran, pengingat tagihan."
        case "Sehat":
            return "Sehat: jadwal olahraga, pola makan, pengingat obat. Bukan pengganti dokter."
        default:
            return actor.persona.isEmpty
                ? actor.role : actor.persona
        }
    }

    private func docsText(_ actor: Actor) -> String {
        var out = ""
        if let s = actor.skillMD, !s.isEmpty {
            out += "SKILL.md kamu (ikuti persis):\n"
                + s + "\n"
        }
        if let s = actor.taskMD, !s.isEmpty {
            out += "TASK.md kamu (tugas berjalan):\n"
                + s + "\n"
        }
        if let s = actor.agentsMD, !s.isEmpty {
            out += "AGENTS.md kamu (aturan kerja):\n"
                + s + "\n"
        }
        if !out.isEmpty {
            out += "Kerjakan sesuai dokumen di atas; " +
                "jangan bertanya ulang hal yang sudah " +
                "tertulis di sana.\n"
        }
        return out
    }

    func setDocs(_ actor: Actor, skill: String,
                 task: String, agents: String) {
        if let i = actors.firstIndex(
            where: { $0.id == actor.id }) {
            actors[i].skillMD = skill
            actors[i].taskMD = task
            actors[i].agentsMD = agents
            save()
        }
    }

    func setEnabled(_ actor: Actor, _ on: Bool) {
        if let i = actors.firstIndex(
            where: { $0.id == actor.id }) {
            actors[i].enabled = on
            save()
        }
    }

    func setJob(_ actor: Actor, job: String) {
        if let i = actors.firstIndex(
            where: { $0.id == actor.id }) {
            actors[i].job = job
            save()
        }
    }

    func setAvatar(_ actor: Actor, data: Data) {
        let attachment = RelayAttachment(
            name: "avatar.jpg", mime: "image/jpeg",
            data: data)
        if let i = actors.firstIndex(
            where: { $0.id == actor.id }) {
            actors[i].avatarThumb =
                Self.thumbnailBase64(attachment)
            save()
        }
    }

    /// Ambil foto profil dari halaman muse.ai akun ini
    /// (img avatar terbesar yang masuk akal) dan jadikan
    /// foto aktornya. Agent tetap foto manual.
    private func syncAccountAvatar(
        _ actor: Actor) async {
        // Foto profil otomatis dimatikan atas permintaan
        // pemilik: webview tidak lagi menampilkan foto
        // profil Muse secara otomatis.
        return
        guard let view = webViews[actor.id] else {
            return
        }
        let src = (try? await view.evaluateJavaScript("""
            (() => {
              const imgs = [...document.images]
                .filter(i => i.src &&
                  i.naturalWidth >= 48 &&
                  i.getBoundingClientRect().width >= 24 &&
                  i.getBoundingClientRect().width <= 220);
              const score = i => {
                const t = ((i.alt || '') + ' ' +
                  i.src).toLowerCase();
                let n = i.getBoundingClientRect().width;
                if (/avatar|profile|profil/.test(t)) {
                  n += 500;
                }
                if (/logo|icon|sprite/.test(t)) n -= 500;
                return n;
              };
              imgs.sort((a, b) => score(b) - score(a));
              return imgs.length ? imgs[0].src : '';
            })()
            """)) as? String
        guard let src, !src.isEmpty else { return }
        let data: Data?
        if src.hasPrefix("data:"),
           let comma = src.firstIndex(of: ",") {
            data = Data(base64Encoded: String(
                src[src.index(after: comma)...]))
        } else if let url = URL(string: src) {
            data = try? await URLSession.shared
                .data(from: url).0
        } else {
            data = nil
        }
        guard let data, UIImage(data: data) != nil
        else { return }
        let thumb = Self.thumbnailBase64(
            RelayAttachment(name: "avatar.jpg",
                            mime: "image/jpeg",
                            data: data))
        if let i = actors.firstIndex(
            where: { $0.id == actor.id }),
           actors[i].avatarThumb != thumb {
            actors[i].avatarThumb = thumb
            save()
        }
    }

    private func grantsText(_ actor: Actor) -> String {
        let mine = permissionGrants.filter {
            $0.actorId == actor.id
        }
        guard !mine.isEmpty else { return "" }
        return " Pemilik sudah mengizinkan SELAMANYA " +
            "kamu membagikan: " +
            mine.map { $0.what }.joined(separator: "; ") +
            " — untuk itu tidak perlu minta izin lagi."
    }

    func decidePermission(_ request: PermissionRequest,
                          decision: String) {
        guard let i = permissionRequests.firstIndex(
            where: { $0.id == request.id }),
              permissionRequests[i].decision == nil
        else { return }
        permissionRequests[i].decision = decision
        if decision == "selamanya" {
            permissionGrants.append(PermissionGrant(
                actorId: request.actorId,
                actorName: request.actorName,
                what: request.what))
        }
        save()
        let label = decision == "sekali"
            ? "DIIZINKAN SEKALI"
            : decision == "selamanya"
                ? "DIIZINKAN SELAMANYA" : "DITOLAK"
        send("@\(request.actorName) [Keputusan izin: " +
             "\(label)] untuk membagikan: " +
             "\(request.what). " +
             (decision == "tolak"
                ? "Jangan bagikan itu ke grup."
                : "Silakan bagikan sekarang ke grup."),
             topicId: request.topicId)
    }

    func revokeGrant(_ grant: PermissionGrant) {
        permissionGrants.removeAll { $0.id == grant.id }
        save()
    }

    /// Status siap per agent: login, parkir, composer.
    /// Aktor API: kesiapan key/base/model saja.
    func refreshHealth(_ actor: Actor) async {
        if isAPIActor(actor) {
            health[actor.id] = apiStatusText(actor)
            return
        }
        guard let view = webViews[actor.id] else { return }
        _ = try? await view.evaluateJavaScript(
            Self.relayScript)
        let probe = (try? await view.evaluateJavaScript("""
            JSON.stringify({
              composer: !!(window.__mgComposer &&
                window.__mgComposer()),
              send: !!(window.__mgClickSend),
              login: /login|sign in|masuk/i
                .test(document.title),
              url: location.pathname
            })
            """)) as? String ?? "{}"
        let parked = isParkedNow(actor)
        let composer = probe.contains(
            "\"composer\":true")
        let login = probe.contains("\"login\":true")
        health[actor.id] =
            (login ? "belum login" : "login ✓") +
            " · " + (parked ? "parkir ✓" : "belum parkir") +
            " · " + (composer ? "composer ✓"
                              : "composer ✗")
    }

    /// Kalibrasi: deteksi composer, tombol kirim, dan
    /// baris balasan di halaman parkir agent ini.
    func calibrate(_ actor: Actor) async -> String {
        if isAPIActor(actor) {
            await refreshHealth(actor)
            return "@\(actor.name) aktor API: tidak " +
                "perlu kalibrasi/parkir. " +
                apiStatusText(actor) + "."
        }
        guard let view = webViews[actor.id] else {
            return "Jendela agent belum terbuka."
        }
        if let parked = actor.parkedURL,
           view.url?.absoluteString != parked,
           let url = URL(string: parked) {
            view.load(URLRequest(url: url))
            try? await Task.sleep(
                nanoseconds: 3_000_000_000)
        }
        _ = try? await view.evaluateJavaScript(
            Self.relayScript)
        let result = (try? await view
            .evaluateJavaScript("""
            JSON.stringify({
              composer: !!(window.__mgComposer &&
                window.__mgComposer()),
              rows: window.__mgRows ?
                window.__mgRows().length : 0,
              url: location.pathname
            })
            """)) as? String ?? "{}"
        let ok = result.contains("\"composer\":true")
        let text = ok
            ? "Kalibrasi ✓ composer terdeteksi, " +
              "relay siap. " + result
            : "Kalibrasi ✗ composer tidak terdeteksi. " +
              "Buka jendela agent, pastikan side chat " +
              "parkir terbuka dan sudah login. " + result
        if let i = actors.firstIndex(
            where: { $0.id == actor.id }) {
            actors[i].calibration = text
            save()
        }
        await refreshHealth(actor)
        return text
    }

    /// Perbaiki agent: kembali ke parkir, muat ulang,
    /// kalibrasi, laporkan status siapnya.
    func fixAgent(_ actor: Actor) async -> String {
        if isAPIActor(actor) {
            return await calibrate(actor)
        }
        if !isParkedNow(actor) {
            return await parkOrCreateSideChat(actor)
        }
        if let view = webViews[actor.id],
           let parked = actor.parkedURL,
           let url = URL(string: parked) {
            view.load(URLRequest(url: url))
            try? await Task.sleep(
                nanoseconds: 3_500_000_000)
        }
        return await calibrate(actor)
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

    func targets(for text: String,
                 topicId: UUID? = nil) -> [Actor] {
        let participants = topicId.flatMap { id in
            topics.first { $0.id == id }?.participantIds
        } ?? []
        let alive = actors.filter { $0.enabled != false }
        let pool = participants.isEmpty ? alive
            : alive.filter {
                participants.contains($0.id)
            }
        let lower = " " + text.lowercased() + " "
        if Self.mentions(lower, "all") ||
            Self.mentions(lower, "semua") {
            let withAgents = Set(pool.filter { $0.kind == "agent" }
                .map { $0.accountId })
            return pool.filter {
                $0.kind == "agent" || !withAgents.contains($0.accountId)
            }
        }
        let hit = pool.filter {
            Self.mentions(lower, $0.name)
        }
        return hit.isEmpty
            ? targets(for: "@all", topicId: topicId) : hit
    }

    func setParticipants(_ topicId: UUID,
                         ids: [String]) {
        if let i = topics.firstIndex(
            where: { $0.id == topicId }) {
            topics[i].participantIds = ids
            save()
        }
    }

    /// Kirim ke chat utama (topicId nil) atau ke chat
    /// khusus satu topik diskusi. Balasan relay masuk ke
    /// tempat yang sama.
    func send(_ text: String, topicId: UUID? = nil,
              attachment: RelayAttachment? = nil) {
        guard !busy,
              !text.isEmpty || attachment != nil
        else { return }
        busy = true
        let shown = text.isEmpty
            ? "[Lampiran: \(attachment?.name ?? "file")]"
            : text
        append(GroupMessage(
            from: "Boss", text: shown,
            attachmentName: attachment?.name,
            attachmentThumb: attachment.flatMap {
                Self.thumbnailBase64($0)
            }), topicId: topicId)
        sendTask = Task {
            // Paralel antar akun, antre di dalam satu akun
            // (agent 1 akun berbagi sesi, jangan tabrakan).
            let lanes = Dictionary(grouping: targets(for: text, topicId: topicId),
                                   by: { $0.accountId })
            await withTaskGroup(of: Void.self) { group in
                for lane in lanes.values {
                    group.addTask {
                        for actor in lane {
                            await self.deliver(
                                actor, from: "Boss",
                                text: shown, hop: 0,
                                topicId: topicId,
                                attachment: attachment)
                        }
                    }
                }
            }
            status = Task.isCancelled ? "Dibatalkan." : "Selesai."
            busy = false
        }
    }

    func cancelSend() { sendTask?.cancel() }

    func notifyReply(_ name: String, _ text: String) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(
            options: [.alert, .sound, .badge]) { _, _ in }
        let content = UNMutableNotificationContent()
        content.title = "Muse Group · @\(name)"
        content.body = String(text.prefix(160))
        content.sound = .default
        center.add(UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content, trigger: nil))
    }

    func react(_ message: GroupMessage,
               emoji: String, topicId: UUID? = nil) {
        func toggle(_ list: inout [GroupMessage]) {
            guard let i = list.firstIndex(
                where: { $0.id == message.id })
            else { return }
            var reactions = list[i].reactions ?? []
            if reactions.contains(emoji) {
                reactions.removeAll { $0 == emoji }
            } else {
                reactions.append(emoji)
            }
            list[i].reactions = reactions
        }
        if let topicId,
           let i = topics.firstIndex(
               where: { $0.id == topicId }) {
            toggle(&topics[i].messages)
        } else {
            toggle(&messages)
        }
        save()
    }

    /// Keputusan diskusi sekali tap jadi tugas:
    /// baris-baris keputusan jadi tugas per agent
    /// yang disebut, atau belum ditugaskan.
    func decisionToTasks(_ message: GroupMessage) {
        let lines = message.text
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(
                in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        for line in lines.prefix(10) {
            let assignee = actors.first {
                line.lowercased().contains(
                    "@" + $0.name.lowercased())
            }?.name ?? ""
            addTask(String(line.prefix(140)),
                    assignee: assignee)
        }
        status = "Keputusan dijadikan tugas di tab Tugas."
    }

    static func permissionAsk(
        in reply: String) -> String? {
        guard let start = reply.range(of: "[IZIN:"),
              let end = reply.range(
                of: "]",
                range: start.upperBound..<reply.endIndex)
        else { return nil }
        let what = reply[start.upperBound..<end.lowerBound]
            .trimmingCharacters(in: .whitespaces)
        return what.isEmpty ? nil : what
    }

    static func thumbnailBase64(
        _ attachment: RelayAttachment) -> String? {
        if attachment.mime.hasPrefix("video/") {
            let tmp = FileManager.default
                .temporaryDirectory
                .appendingPathComponent(attachment.name)
            try? attachment.data.write(to: tmp)
            let asset = AVURLAsset(url: tmp)
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = true
            guard let cg = try? gen.copyCGImage(
                at: CMTime(seconds: 0.5,
                           preferredTimescale: 600),
                actualTime: nil) else { return nil }
            return UIImage(cgImage: cg)
                .jpegData(compressionQuality: 0.7)?
                .base64EncodedString()
        }
        guard attachment.mime.hasPrefix("image/"),
              let image = UIImage(data: attachment.data)
        else { return nil }
        let maxSide: CGFloat = 480
        let scale = min(1, maxSide /
            max(image.size.width, image.size.height))
        let size = CGSize(
            width: image.size.width * scale,
            height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        let thumb = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return thumb.jpegData(compressionQuality: 0.7)?
            .base64EncodedString()
    }

    func append(_ message: GroupMessage,
                topicId: UUID?) {
        if let topicId,
           let i = topics.firstIndex(
               where: { $0.id == topicId }) {
            topics[i].messages.append(message)
            topics[i].messages =
                Array(topics[i].messages.suffix(500))
        } else {
            messages.append(message)
        }
        save()
    }

    func topicMessages(_ topicId: UUID) -> [GroupMessage] {
        topics.first { $0.id == topicId }?.messages ?? []
    }

    func deleteTopic(_ topic: Topic) {
        topics.removeAll { $0.id == topic.id }
        save()
    }

    func deleteMessages(_ ids: Set<UUID>) {
        messages.removeAll { ids.contains($0.id) }
        save()
    }

    func deleteTopicMessages(_ topicId: UUID,
                             ids: Set<UUID>) {
        if let i = topics.firstIndex(
            where: { $0.id == topicId }) {
            topics[i].messages.removeAll {
                ids.contains($0.id)
            }
            save()
        }
    }

    func deleteTopics(_ ids: Set<UUID>) {
        topics.removeAll { ids.contains($0.id) }
        save()
    }

    /// @nama hanya bila batas kata: "@data" tidak
    /// membangunkan Data di dalam "@database", dan
    /// "@all" tidak cocok di "@allow".
    static func mentions(_ text: String,
                         _ name: String) -> Bool {
        let escaped = NSRegularExpression
            .escapedPattern(for: name.lowercased())
        return text.lowercased().range(
            of: "@" + escaped + "(?![a-z0-9])",
            options: .regularExpression) != nil
    }

    private func deliver(_ actor: Actor, from: String,
                         text: String, hop: Int,
                         topicId: UUID? = nil,
                         attachment: RelayAttachment? = nil,
                         visited: Set<String> = [])
        async {
        status = "Mengantar ke \(actor.name)…"
        if !typing.contains(actor.name) {
            typing.append(actor.name)
        }
        defer { typing.removeAll { $0 == actor.name } }
        let roster = actors
            .filter { $0.id != actor.id }
            .map { "@\($0.name) (\($0.role))" }
            .joined(separator: ", ")
        let persona = "Kamu adalah " +
            (actor.kind == "agent" ? "agent " : "") +
            "\"\(actor.name)\" (\(actor.role)) di grup " +
            "Muse Group.\n" +
            "JOB KAMU: \(jobText(actor))\n" +
            "ATURAN KERJA: Kerjakan HANYA yang sesuai " +
            "job kamu, jangan asal mengerjakan bagian " +
            "agent lain. Kalau permintaan di luar job " +
            "kamu, atau kamu belum bisa/belum selesai " +
            "mengerjakannya, jangan diam dan jangan " +
            "mengarang: jelaskan singkat kendalanya " +
            "lalu minta bantuan dengan menyebut @nama " +
            "agent yang tepat. Anggota lain: " +
            "\(roster).\n" +
            "ATURAN IZIN BERBAGI: Sebelum membagikan " +
            "memory, file, atau info pribadi pemilik " +
            "akunmu ke grup, kamu WAJIB minta izin " +
            "dulu dengan menulis satu baris persis: " +
            "[IZIN: isi singkat yang mau dibagikan] lalu " +
            "berhenti dan tunggu keputusan pemilik di " +
            "pesan berikutnya. Jangan bagikan sebelum " +
            "diizinkan." +
            grantsText(actor) + "\n" +
            docsText(actor) +
            "Jawab HANYA sebagai \(actor.name).\n"
        let topicTitle = topicId.flatMap { id in
            topics.first { $0.id == id }?.title }
        // Judul diskusi di baris pertama supaya
        // side chat parkir agent mengikuti nama
        // diskusinya.
        let relay = (topicTitle.map {
                "Diskusi: \($0)\n" } ?? "") +
            persona +
            "[Muse Group — dari \(from)] \(text)\n" +
            "Balas di grup; sebut @nama bila perlu membangunkan " +
            "anggota lain."
        guard let rawReply = await relaySend(
            actor, relay, attachment: attachment),
              !rawReply.isEmpty else {
            if !Task.isCancelled {
                append(GroupMessage(
                    from: actor.name,
                    text: "⚠️ Tidak ada balasan (" +
                        (lastError[actor.name] ??
                         "balasan tidak terpanen") +
                        "). Buka tab Kru → @\(actor.name), " +
                        (isAPIActor(actor)
                            ? "atur base URL/API key/model " +
                              "lewat Atur API, lalu kirim lagi."
                            : "pastikan login dan chat grup " +
                              "terbuka, lalu kirim lagi.")),
                    topicId: topicId)
            }
            return
        }
        // Dedupe lapis kedua di titik deliver: berlaku
        // untuk semua aktor (agent Muse, layanan webview,
        // API) sebelum balon grup + teruskan router,
        // bukan hanya panen webview.
        let reply = dedupeReply(rawReply)
        append(GroupMessage(from: actor.name, text: reply),
               topicId: topicId)
        notifyReply(actor.name, reply)
        if let what = Self.permissionAsk(in: reply) {
            let request = PermissionRequest(
                actorId: actor.id,
                actorName: actor.name, what: what,
                topicId: topicId)
            permissionRequests.append(request)
            save()
            append(GroupMessage(
                from: actor.name,
                text: "Minta izin membagikan ke grup: " +
                    what,
                permissionId: request.id),
                topicId: topicId)
            return
        }
        // Router anti-loop: teruskan @mention, maks 6 lompatan,
        // konfirmasi kosong tidak membangunkan siapa pun.
        guard hop < 6, !isEmptyConfirmation(reply) else { return }
        // Agent/akun mati tidak dibangunkan router;
        // yang sudah bicara di rantai ini tidak
        // dibangunkan lagi (anti ping-pong A-B-A).
        let chain = visited.union([actor.id])
        let mentioned = actors.filter {
            $0.id != actor.id && $0.enabled != false &&
            !chain.contains($0.id) &&
            Self.mentions(reply, $0.name)
        }
        for target in mentioned {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await deliver(target, from: actor.name,
                          text: reply, hop: hop + 1,
                          topicId: topicId,
                          visited: chain)
        }
    }

    /// Aktor format OpenAI: POST {base}/chat/completions
    /// dengan Bearer key akunnya (agent di bawah akun
    /// OpenAI memakai key/base/model akun itu). Error
    /// hanya menyebut status/penyebab umum — API key
    /// dan isi respons error tidak pernah masuk
    /// chat/log.
    private func openAIReply(_ actor: Actor,
                             _ text: String) async -> String? {
        let account = account(of: actor)
        let key = (account.apiKey ?? "")
            .trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else {
            lastError[actor.name] =
                "API key belum diisi di menu Kru"
            return nil
        }
        let base = apiBase(of: actor)
        guard base.hasPrefix("https://"),
              let url = URL(string: base +
                "/chat/completions") else {
            lastError[actor.name] =
                "base URL API harus https:// (atur di Kru)"
            return nil
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 120
        req.setValue("Bearer " + key,
                     forHTTPHeaderField: "Authorization")
        req.setValue("application/json",
                     forHTTPHeaderField: "Content-Type")
        let model = (account.apiModel ?? "")
            .trimmingCharacters(in: .whitespaces)
        let body: [String: Any] = [
            "model": model.isEmpty
                ? "gpt-4o-mini" : model,
            "messages": [["role": "user",
                          "content": text]]]
        req.httpBody = try? JSONSerialization
            .data(withJSONObject: body)
        // Jangan teruskan pesan mentah koneksi yang bisa
        // memuat URL/key; cukup penyebab umum.
        guard let (data, response) = try? await URLSession
            .shared.data(for: req) else {
            lastError[actor.name] =
                "API tidak menjawab (jaringan/timeout)"
            return nil
        }
        if let http = response as? HTTPURLResponse,
           !(200...299).contains(http.statusCode) {
            lastError[actor.name] =
                "API menjawab HTTP \(http.statusCode) " +
                "(cek base URL/model/API key di Kru)"
            return nil
        }
        guard let obj = try? JSONSerialization
                .jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"]
                as? [[String: Any]],
              let msg = choices.first?["message"]
                as? [String: Any]
        else {
            lastError[actor.name] = "API tidak menjawab"
            return nil
        }
        // content bisa string, atau array bagian teks.
        let reply: String
        if let content = msg["content"] as? String {
            reply = content
        } else if let parts = msg["content"]
                    as? [[String: Any]] {
            reply = parts.compactMap {
                $0["text"] as? String
            }.filter { !$0.isEmpty }
                .joined(separator: "\n")
        } else {
            reply = ""
        }
        guard !reply.isEmpty else {
            lastError[actor.name] = "API tidak menjawab"
            return nil
        }
        return reply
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

    /// Antar pesan: snapshot baris sebelum kirim, isi +
    /// Enter terverifikasi, panen beda himpunan baris baru
    /// sesudah pesan terkirim. Mekanisme diadaptasi dari
    /// resep Muse-Productive (pianpilova-web).
    private func relaySend(
        _ actor: Actor, _ text: String,
        attachment: RelayAttachment? = nil)
        async -> String? {
        // Aktor format OpenAI (termasuk agent di bawah
        // akun OpenAI): POST chat/completions, tanpa
        // webview/parkir.
        if isAPIActor(actor) {
            if attachment != nil {
                lastError[actor.name] =
                    "lampiran belum didukung aktor API OpenAI"
                return nil
            }
            return await openAIReply(actor, text)
        }
        let view = webView(for: actor)
        // Gerbang parkir: relay tidak pernah kirim ke
        // obrolan utama. Tanpa parkir side chat, berhenti
        // dengan instruksi; bila jendela sedang di tempat
        // lain, kembali dulu ke URL parkirnya.
        guard let parked = actor.parkedURL,
              let parkedURL = URL(string: parked) else {
            lastError[actor.name] =
                "belum diparkir di side chat"
            status = "@\(actor.name) belum diparkir. " +
                "Buka tab Kru → @\(actor.name), buat/buka " +
                "side chat khusus grup, lalu tap " +
                "\"Parkir di chat ini\"."
            return nil
        }
        if view.url?.absoluteString != parked {
            view.load(URLRequest(url: parkedURL))
            try? await Task.sleep(
                nanoseconds: 2_500_000_000)
        }
        // Suntik inti relay + tunggu kolom ketik siap.
        let relayJS = Self.relayScript
        var ready = false
        for _ in 0..<20 {
            if Task.isCancelled { return nil }
            _ = try? await view.evaluateJavaScript(relayJS)
            let probe = try? await view.evaluateJavaScript(
                "!!(window.__mgComposer && " +
                "window.__mgComposer())")
            if (probe as? Bool) == true { ready = true; break }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        guard ready else {
            lastError[actor.name] = "kolom ketik belum siap"; status = "Kolom ketik \(actor.name) belum siap — " +
                "buka jendelanya di tab Akun, login, dan buka " +
                "chat relay khusus."
            return nil
        }
        let beforeRows = await rows(view)
        // Isi kolom: coba sampai 3x. Editor muse.ai adalah
        // contenteditable di webview tersembunyi; fokus dan
        // seleksi bisa belum siap pada percobaan pertama.
        // __mgFill mengembalikan diagnostik JSON (strategi
        // yang berhasil / alasan gagal) untuk screenshot.
        var fillDiag = ""
        var filledOK = false
        for attempt in 0..<4 {
            if attempt == 1 {
                // Pemulihan: webview mungkin kembali ke
                // daftar chat/home atau composer hilang.
                // Muat ulang URL parkir dan tunggu siap.
                view.load(URLRequest(url: parkedURL))
                try? await Task.sleep(
                    nanoseconds: 3_500_000_000)
                _ = try? await view
                    .evaluateJavaScript(relayJS)
                for _ in 0..<15 {
                    let probe = try? await view
                        .evaluateJavaScript(
                            "!!(window.__mgComposer && " +
                            "window.__mgComposer())")
                    if (probe as? Bool) == true { break }
                    _ = try? await view
                        .evaluateJavaScript(relayJS)
                    try? await Task.sleep(
                        nanoseconds: 1_000_000_000)
                }
            } else if attempt > 1 {
                _ = try? await view.evaluateJavaScript(relayJS)
                try? await Task.sleep(
                    nanoseconds: 700_000_000)
            }
            // __mgFill async (ada sleep antar strategi):
            // evaluateJavaScript TIDAK menunggu Promise,
            // hasilnya nil walau kolom terisi — itu sebabnya
            // teks nyangkut di composer dan tidak terkirim.
            // callAsyncJavaScript menunggu Promise-nya.
            let filled = try? await view.callAsyncJavaScript(
                "return await window.__mgFill(text);",
                arguments: ["text": text],
                in: nil, contentWorld: .page)
            if let s = filled as? String {
                fillDiag = s
                if s.contains("\"ok\":true") {
                    filledOK = true; break
                }
            }
        }
        let probe = "[Muse Group"
        guard filledOK else {
            lastError[actor.name] =
                "isi kolom tidak terverifikasi " + fillDiag
            status = "Isi kolom \(actor.name) tidak " +
                "terverifikasi. \(fillDiag)"
            return nil
        }
        // Lampiran: suntikkan ke input file muse.ai
        // sebelum menekan kirim.
        if let attachment {
            let attached = (try? await view
                .callAsyncJavaScript(
                    "return await window.__mgAttach(" +
                    "name, mime, b64);",
                    arguments: [
                        "name": attachment.name,
                        "mime": attachment.mime,
                        "b64": attachment.data
                            .base64EncodedString(),
                    ],
                    in: nil, contentWorld: .page))
                as? String
            if attached != "attached" {
                lastError[actor.name] =
                    "lampiran gagal ditempel (" +
                    "\(attached ?? "tanpa hasil"))"
                return nil
            }
            try? await Task.sleep(
                nanoseconds: 1_500_000_000)
        }
        // Tombol kirim dulu (Enter di composer mobile
        // sering cuma membuat baris baru), Enter cadangan.
        _ = try? await view.evaluateJavaScript(
            "window.__mgClickSend()")
        var sent = await verifySent(view, probe: probe)
        if !sent {
            _ = try? await view.evaluateJavaScript(
                "window.__mgEnter()")
            sent = await verifySent(view, probe: probe)
            if !sent {
                _ = try? await view.evaluateJavaScript(
                    "window.__mgClickSend()")
                sent = await verifySent(view, probe: probe)
            }
        }
        guard sent else {
            lastError[actor.name] = "kirim tidak terverifikasi"; status = "Pesan ke \(actor.name) tidak terverifikasi " +
                "terkirim."
            return nil
        }
        status = "Menunggu balasan \(actor.name)…"
        var lastCandidate = ""
        var stable = 0
        for _ in 0..<90 {
            if Task.isCancelled { return nil }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            let nowRows = await rows(view)
            let candidate = newReply(before: beforeRows,
                                     after: nowRows,
                                     sentText: text)
            if let candidate, !candidate.isEmpty {
                // Selama tombol stop/generating masih
                // aktif, balasan belum final walau teks
                // jeda lebih lama dari ambang stabil.
                let busyRaw = try? await view
                    .evaluateJavaScript(
                        "String(window.__mgBusy ? " +
                        "window.__mgBusy() : false)")
                if (busyRaw as? String) == "true" {
                    stable = 0
                    lastCandidate = candidate
                    continue
                }
                if candidate == lastCandidate {
                    stable += 1
                    // Tunggu teks tidak berubah ~4 detik
                    // (setara Android/desktop: poll 2 dtk
                    // x stabil 2). Streaming Gemini jeda
                    // antarparagraf; stabil 1 dtk memanen
                    // paragraf pertama saja.
                    if stable >= 4 { return candidate }
                } else {
                    stable = 0
                    lastCandidate = candidate
                }
            }
        }
        // Timeout panen: jangan tampilkan potongan
        // seolah balasan utuh.
        return lastCandidate.isEmpty ? nil
            : lastCandidate +
              "\n\n[balasan mungkin terpotong: " +
              "timeout panen, cek jendela aktor]"
    }

    private func verifySent(_ view: WKWebView,
                            probe: String) async -> Bool {
        for _ in 0..<10 {
            try? await Task.sleep(nanoseconds: 400_000_000)
            let value = try? await view.evaluateJavaScript(
                "window.__mgInputValue()")
            if let value = value as? String,
               !value.contains(probe) {
                return true
            }
        }
        return false
    }

    private func rows(_ view: WKWebView) async -> [String] {
        let result = try? await view.evaluateJavaScript(
            "JSON.stringify(window.__mgRows())")
        guard let json = result as? String,
              let data = json.data(using: .utf8),
              let rows = try? JSONDecoder().decode(
                  [String].self, from: data) else { return [] }
        return rows
    }

    /// Baris baru sesudah pesan terkirim, beda himpunan
    /// multiset terhadap snapshot sebelum kirim.
    private func newReply(before: [String], after: [String],
                          sentText: String) -> String? {
        var pool = before
        var fresh: [String] = []
        for row in after {
            if let idx = pool.firstIndex(of: row) {
                pool.remove(at: idx)
            } else {
                fresh.append(row)
            }
        }
        let probe = "[Muse Group"
        guard let sentIdx = fresh.firstIndex(where: {
            $0.contains(probe)
        }) else {
            // Cadangan: baris baru terakhir yang bukan
            // potongan pesan terkirim. Tetap deduplikasi:
            // satu baris panen bisa memuat blok dobel.
            return fresh.last(where: {
                $0.count > 1 && !$0.contains(probe)
            }).map { dedupeReply($0) }
        }
        let candidates = fresh[(sentIdx + 1)...].filter {
            $0.count > 1 && !$0.contains(probe)
        }
        // Gabungkan semua paragraf respons baru yang
        // berurutan (Gemini memecah balasan per paragraf).
        return candidates.isEmpty ? nil
            : dedupeReply(
                candidates.joined(separator: "\n\n"))
    }

    /// DOM sebagian layanan memuat balasan yang sama dua
    /// kali (node bersarang sama panjang lolos saring
    /// superset __mgRows). Polanya tidak selalu paruh ==
    /// paruh: bisa ada baris pembuka/status di antara dua
    /// salinan, atau pembuka ikut dobel sebelum isi dobel
    /// (kasus @Akademik). Runtuhkan salinan kedua dari
    /// blok paragraf ternormalisasi yang sama dan berdekatan
    /// (jeda maks 3 paragraf); pengulangan jauh dan
    /// paragraf pendek yang sah tidak disentuh.
    private func dedupeReply(_ text: String) -> String {
        func norm(_ s: String) -> String {
            s.replacingOccurrences(of: "“", with: "\"")
                .replacingOccurrences(of: "”", with: "\"")
                .replacingOccurrences(of: "‘", with: "'")
                .replacingOccurrences(of: "’", with: "'")
                .components(separatedBy:
                    .whitespacesAndNewlines)
                .filter { !$0.isEmpty }
                .joined(separator: " ")
                .lowercased()
        }
        var parts = text.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(
                in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        // Buang gema prompt relay yang ikut terpanen
        // (kasus Grok: baris "Anda" + persona/JOB/ATURAN
        // prompt kita muncul di tengah balasan).
        parts = parts.enumerated().filter { idx, part in
            let n = norm(part)
            if n == "anda" || n == "you" {
                let next = idx + 1 < parts.count
                    ? norm(parts[idx + 1]) : ""
                return !next.hasPrefix("kamu adalah ")
            }
            if n.hasPrefix("kamu adalah ") &&
                n.contains("di grup muse group") {
                return false
            }
            let markers = ["job kamu:", "aturan kerja:",
                "aturan izin berbagi:",
                "jawab hanya sebagai ",
                "[muse group — dari",
                "[muse group - dari",
                "balas di grup; sebut @nama"]
            return !markers.contains {
                n.hasPrefix($0) }
        }.map { $0.element }
        while parts.count >= 2 {
            let norms = parts.map(norm)
            var best: (len: Int, gap: Int, first: Int,
                       second: Int)? = nil
            for first in parts.indices {
                for len in 1...(parts.count - first) {
                    let block = Array(
                        norms[first..<(first + len)])
                    // Paragraf tunggal pendek yang persis
                    // berurutan (pembuka @Akademik dobel)
                    // juga diruntuhkan; yang berjeda tetap
                    // wajib >=40 karakter.
                    guard len == 1 || block.reduce(0, {
                        $0 + $1.count }) >= 40 else {
                        continue
                    }
                    let lo = first + len
                    let hi = min(parts.count - len,
                                 lo + 3)
                    guard hi >= lo else { continue }
                    for second in lo...hi {
                        let slice = Array(
                            norms[second..<(second + len)])
                        guard slice == block,
                              len > 1 || second == lo
                              || block[0].count >= 40
                        else { continue }
                        let gap = second - lo
                        if best == nil || len > best!.len ||
                            (len == best!.len &&
                             gap < best!.gap) {
                            best = (len, gap, first, second)
                        }
                    }
                }
            }
            guard let hit = best else { break }
            parts.removeSubrange(
                hit.second..<(hit.second + hit.len))
        }
        return parts.joined(separator: "\n\n")
    }

    private static let relayScript = """
// Inti relay Muse Group — mekanisme diadaptasi dari resep
// Muse-Productive (pianpilova-web): snapshot baris sebelum
// kirim, isi terverifikasi, Enter terverifikasi, panen beda
// himpunan. Ditulis ulang untuk Muse Group.
// Catatan audit 2026-12-18: querySelector textarea/
// contenteditable pertama sering bukan composer chat, dan
// execCommand insertText gagal di webview tersembunyi bila
// seleksi belum masuk editor. Karena itu composer dipilih
// dengan skor (terlihat, lebar, dekat bawah, bukan search),
// seleksi dipasang eksplisit, dan isi dicoba berlapis:
// execCommand -> beforeinput -> paste -> set langsung.
window.__mgNorm = (s) => (s || '')
  .replace(/[“”]/g, '"').replace(/[‘’]/g, "'")
  .replace(/\\s+/g, ' ').trim().toLowerCase();
window.__mgComposer = () => {
  const cands = [...document.querySelectorAll(
    'textarea,[contenteditable="true"],' +
    '[contenteditable=""],[role="textbox"]')];
  let best = null, bestScore = -1e9;
  for (const el of cands) {
    if (el.disabled || el.readOnly) continue;
    const r = el.getBoundingClientRect();
    const cs = getComputedStyle(el);
    if (r.width < 80 || r.height < 14) continue;
    if (cs.display === 'none' ||
        cs.visibility === 'hidden') continue;
    const hint = ((el.getAttribute('placeholder') || '') +
      ' ' + (el.getAttribute('aria-label') || '') +
      ' ' + (el.getAttribute('data-placeholder') || ''))
      .toLowerCase();
    if (/search|cari|login|email|password|kata sandi/
        .test(hint)) continue;
    if (el.type === 'search' || el.type === 'email' ||
        el.type === 'password') continue;
    let score = r.bottom + r.width;
    if (el.isContentEditable) score += 500;
    if (el.getAttribute('role') === 'textbox') score += 200;
    if (/message|pesan|chat|tulis|ask|reply|balas/
        .test(hint)) score += 1000;
    if (score > bestScore) { bestScore = score; best = el; }
  }
  return best;
};
window.__mgValue = (input) => input
  ? (input.value ?? input.innerText ??
     input.textContent ?? '') : '';
window.__mgBusy = () => {
  const els = document.querySelectorAll(
    'button,[role="button"]');
  for (const el of els) {
    const r = el.getBoundingClientRect();
    if (r.width === 0 || r.height === 0) continue;
    const label = ((el.getAttribute('aria-label') || '') +
      ' ' + (el.getAttribute('title') || '') + ' ' +
      (el.innerText || '')).trim().toLowerCase();
    if (/^(stop|hentikan|berhenti)$/.test(label) ||
        /stop (generating|response|streaming)|hentikan (respons|generasi|jawaban)/.test(label))
      return true;
  }
  return false;
};
window.__mgRows = () => {
  const input = window.__mgComposer();
  let root = document.body;
  if (input) {
    let el = input;
    for (let i = 0; i < 8 && el.parentElement; i++) {
      el = el.parentElement;
      const sib = [...el.children].find(c =>
        !c.contains(input) &&
        c.scrollHeight > c.clientHeight + 40 &&
        (c.innerText || '').trim().length > 0);
      if (sib) { root = sib; break; }
    }
  }
  const nodes = root.querySelectorAll(
    'model-response,.model-response-text,' +
    'message-content,article,' +
    '[data-message-author-role],' +
    '[class*="message"],[class*="bubble"]');
  let texts = [...nodes]
    .map(n => (n.innerText || '').trim())
    .filter(s => s.length > 0 && !/^(memeriksa percakapan|checking the conversation|percakapan dengan gemini|conversation with gemini|gemini membalas|gemini is responding|gemini adalah ai|gemini can make mistakes|masih mengirim|sending|tampilkan lebih banyak|show more|see more|balas di grup;|sebut @nama bila perlu|grok$|gemini$|deepseek$|kimi$|qwen$|doubao$|copilot$|mistral$|claude$|chatgpt$|sumber$|sources$|bagikan$|share$|salin$|copy$|suka$|tidak suka$|like$|dislike$)/i.test(s));
  texts = texts.filter((s, i) =>
    !texts.some((o, j) => j !== i && s.length > o.length &&
      s.includes(o)));
  if (texts.length < 2) {
    texts = (root.innerText || '').split('\\n')
      .map(s => s.trim()).filter(s => s.length > 1 && !/^(memeriksa percakapan|checking the conversation|percakapan dengan gemini|conversation with gemini|gemini membalas|gemini is responding|gemini adalah ai|gemini can make mistakes|masih mengirim|sending|tampilkan lebih banyak|show more|see more|balas di grup;|sebut @nama bila perlu|grok$|gemini$|deepseek$|kimi$|qwen$|doubao$|copilot$|mistral$|claude$|chatgpt$|sumber$|sources$|bagikan$|share$|salin$|copy$|suka$|tidak suka$|like$|dislike$)/i.test(s));
  }
  return texts.slice(-80);
};
window.__mgFill = async (text) => {
  const sleep = (ms) =>
    new Promise(r => setTimeout(r, ms));
  const input = window.__mgComposer();
  if (!input) return JSON.stringify(
    {ok: false, why: 'composer-tidak-ketemu'});
  const tag = input.tagName.toLowerCase() +
    (input.isContentEditable ? '/editable' : '');
  const check = () => window.__mgNorm(
    window.__mgValue(input)).includes('muse group');
  const diag = (ok, how) => JSON.stringify({ok, how, tag,
    val: window.__mgValue(input).slice(0, 60)});
  try {
    input.scrollIntoView({block: 'center'});
  } catch (e) {}
  input.focus();
  try { input.click(); } catch (e) {}
  await sleep(200);
  const selectAll = () => {
    input.focus();
    if (input.setSelectionRange) {
      try {
        input.setSelectionRange(0,
          (input.value || '').length);
      } catch (e) {}
    } else {
      const sel = window.getSelection();
      const range = document.createRange();
      range.selectNodeContents(input);
      sel.removeAllRanges();
      sel.addRange(range);
    }
  };
  // 1) execCommand dengan seleksi eksplisit.
  selectAll();
  let done = false;
  try {
    done = document.execCommand('insertText', false, text);
  } catch (e) {}
  await sleep(250);
  if (done && check()) return diag(true, 'exec');
  // 2) beforeinput (editor Lexical/ProseMirror).
  selectAll();
  try {
    input.dispatchEvent(new InputEvent('beforeinput', {
      inputType: 'insertText', data: text,
      bubbles: true, cancelable: true}));
  } catch (e) {}
  await sleep(250);
  if (check()) return diag(true, 'beforeinput');
  // 3) Paste sintetis.
  selectAll();
  try {
    const dt = new DataTransfer();
    dt.setData('text/plain', text);
    input.dispatchEvent(new ClipboardEvent('paste', {
      clipboardData: dt, bubbles: true,
      cancelable: true}));
  } catch (e) {}
  await sleep(250);
  if (check()) return diag(true, 'paste');
  // 4) Set langsung + event input (React tracker hack).
  if (input.tagName === 'TEXTAREA' ||
      input.tagName === 'INPUT') {
    const proto = input.tagName === 'TEXTAREA'
      ? HTMLTextAreaElement.prototype
      : HTMLInputElement.prototype;
    const setter = Object.getOwnPropertyDescriptor(
      proto, 'value').set;
    if (input._valueTracker) {
      input._valueTracker.setValue('');
    }
    setter.call(input, text);
  } else {
    input.textContent = text;
  }
  try {
    input.dispatchEvent(new InputEvent('input', {
      inputType: 'insertText', data: text,
      bubbles: true}));
  } catch (e) {
    input.dispatchEvent(
      new Event('input', {bubbles: true}));
  }
  input.dispatchEvent(new Event('change',
    {bubbles: true}));
  await sleep(300);
  if (check()) return diag(true, 'direct');
  return diag(false, 'semua-strategi-gagal');
};
window.__mgAttach = async (name, mime, b64) => {
  const bytes = Uint8Array.from(atob(b64),
    c => c.charCodeAt(0));
  const file = new File([bytes], name, {type: mime});
  const findInput = () =>
    document.querySelector('input[type="file"]');
  let input = findInput();
  if (!input) {
    const btns = [...document.querySelectorAll(
      'button, [role="button"]')];
    const label = e => ((e.getAttribute(
      'aria-label') || '') + ' ' +
      (e.textContent || '')).toLowerCase();
    const hit = btns.find(e =>
      /lampiran|attach|unggah|upload|tambah file|add file/
        .test(label(e)) && e.offsetParent !== null);
    if (hit) {
      hit.click();
      await new Promise(r => setTimeout(r, 900));
      input = findInput();
    }
  }
  if (input) {
    try {
      const dt = new DataTransfer();
      dt.items.add(file);
      input.files = dt.files;
      input.dispatchEvent(new Event('input',
        {bubbles: true}));
      input.dispatchEvent(new Event('change',
        {bubbles: true}));
      return 'attached';
    } catch (e) { /* lanjut ke drop */ }
  }
  // Cadangan: jatuhkan file ke kolom ketik.
  const box = window.__mgComposer &&
    window.__mgComposer();
  if (box) {
    const dt = new DataTransfer();
    dt.items.add(file);
    for (const type of ['dragenter','dragover','drop']) {
      box.dispatchEvent(new DragEvent(type,
        {bubbles: true, cancelable: true,
         dataTransfer: dt}));
    }
    return 'attached';
  }
  return 'no-input';
};
window.__mgEnter = () => {
  const input = window.__mgComposer();
  if (!input) return false;
  input.focus();
  for (const type of ['keydown', 'keypress', 'keyup']) {
    input.dispatchEvent(new KeyboardEvent(type, {
      key: 'Enter', code: 'Enter', keyCode: 13, which: 13,
      bubbles: true, cancelable: true}));
  }
  return true;
};
window.__mgClickSend = () => {
  const input = window.__mgComposer();
  const buttons = [...document.querySelectorAll(
    'button:not([disabled])')].filter(b => {
      const r = b.getBoundingClientRect();
      return r.width > 0 && r.height > 0;
    });
  let send = buttons.find(b =>
    /send|kirim/i.test(
      b.getAttribute('aria-label') || ''));
  if (!send && input) {
    const ir = input.getBoundingClientRect();
    const near = buttons.filter(b => {
      const r = b.getBoundingClientRect();
      return Math.abs(r.top - ir.top) < 120 &&
        r.left > ir.left + ir.width * 0.5;
    });
    if (near.length) send = near[near.length - 1];
  }
  if (!send) return false;
  send.click();
  return true;
};
window.__mgInputValue = () =>
  window.__mgValue(window.__mgComposer()).trim();

"""

    func addTopic(_ title: String,
                  participantIds: [String] = []) {
        topics.insert(Topic(
            title: title,
            participantIds: participantIds), at: 0)
        save()
    }
    func addTask(_ title: String, assignee: String) {
        tasks.insert(TaskItem(title: title,
                              assignee: assignee), at: 0)
        save()
    }
    func deleteTask(_ task: TaskItem) {
        tasks.removeAll { $0.id == task.id }
        save()
    }
    func toggleTask(_ task: TaskItem) {
        if let i = tasks.firstIndex(where: { $0.id == task.id }) {
            tasks[i].done.toggle(); save()
        }
    }
    func saveNotes(_ text: String) { notes = text; save() }

    func save() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(actors) {
            defaults.set(data, forKey: "actors")
        }
        if let data = try? JSONEncoder().encode(
            Array(messages.suffix(500))) {
            defaults.set(data, forKey: "messages")
        }
        if let data = try? JSONEncoder().encode(topics) {
            defaults.set(data, forKey: "topics")
        }
        if let data = try? JSONEncoder().encode(tasks) {
            defaults.set(data, forKey: "tasks")
        }
        defaults.set(notes, forKey: "notes")
        if let data = try? JSONEncoder().encode(
            permissionRequests) {
            defaults.set(data, forKey: "permissionRequests")
        }
        if let data = try? JSONEncoder().encode(
            permissionGrants) {
            defaults.set(data, forKey: "permissionGrants")
        }
    }

    private func load() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: "actors"),
           let saved = try? JSONDecoder().decode(
               [Actor].self, from: data), !saved.isEmpty {
            actors = saved
            // Agent bawaan baru (Reverse/Akademik/
            // Travel) ditambahkan ke pengguna lama.
            let defaults: [Actor] = [
                Actor(id: "agent-reverse",
                      name: "Reverse",
                      role: "Reverse Engineering & Build",
                      kind: "agent", accountId: "scout"),
                Actor(id: "agent-akademik",
                      name: "Akademik",
                      role: "Perkuliahan & Skripsi",
                      kind: "agent", accountId: "scout"),
                Actor(id: "agent-bisnis",
                      name: "Bisnis",
                      role: "Bisnis & Usaha",
                      kind: "agent", accountId: "scout"),
                Actor(id: "agent-konten",
                      name: "Konten",
                      role: "Konten & Media Sosial",
                      kind: "agent", accountId: "scout"),
                Actor(id: "agent-data",
                      name: "Data",
                      role: "Data & Statistik",
                      kind: "agent", accountId: "scout"),
                Actor(id: "agent-keuangan",
                      name: "Keuangan",
                      role: "Keuangan Pribadi",
                      kind: "agent", accountId: "scout"),
                Actor(id: "agent-sehat",
                      name: "Sehat",
                      role: "Kesehatan & Kebugaran",
                      kind: "agent", accountId: "scout"),
                Actor(id: "agent-travel",
                      name: "Travel",
                      role: "Tiket & Perjalanan",
                      kind: "agent", accountId: "scout"),
                Actor(id: "gemini", name: "Gemini",
                      role: "Google Gemini",
                      kind: "account",
                      accountId: "gemini",
                      job: "Riset & Multimodal: meneliti topik, membaca foto/video/dokumen, merangkum, membandingkan pilihan, dan memberi pendapat kedua. Bukan eksekutor file/kode; hasil riset diserahkan ke @Scout atau agent terkait untuk dieksekusi.", service: "gemini"),
                // Pengguna lama juga dapat aktor
                // @OpenAI default, sama seperti
                // pengguna baru.
                Actor(id: "openai", name: "OpenAI",
                      role: "Format OpenAI (API)",
                      kind: "account",
                      accountId: "openai",
                      job: Self.risetJob,
                      service: "openai",
                      apiBase: "https://api.openai.com/v1",
                      apiModel: "gpt-4o-mini"),
            ]
            for d in defaults + [Actor(
                id: "copilot", name: "Copilot",
                role: "Microsoft Copilot", kind: "account",
                accountId: "copilot",
                job: "Riset & Multimodal: meneliti topik, membaca foto/video/dokumen, merangkum, membandingkan pilihan, dan memberi pendapat kedua. Bukan eksekutor file/kode; hasil riset diserahkan ke @Scout atau agent terkait untuk dieksekusi.", service: "copilot"), Actor(
                id: "grok", name: "Grok",
                role: "Grok AI", kind: "account",
                accountId: "grok",
                job: "Riset & Multimodal: meneliti topik, membaca foto/video/dokumen, merangkum, membandingkan pilihan, dan memberi pendapat kedua. Bukan eksekutor file/kode; hasil riset diserahkan ke @Scout atau agent terkait untuk dieksekusi.", service: "grok"), Actor(
                id: "mistral", name: "Mistral",
                role: "Mistral Le Chat", kind: "account",
                accountId: "mistral",
                job: "Riset & Multimodal: meneliti topik, membaca foto/video/dokumen, merangkum, membandingkan pilihan, dan memberi pendapat kedua. Bukan eksekutor file/kode; hasil riset diserahkan ke @Scout atau agent terkait untuk dieksekusi.", service: "mistral"), Actor(
                id: "deepseek", name: "DeepSeek",
                role: "DeepSeek AI", kind: "account",
                accountId: "deepseek",
                job: "Riset & Multimodal: meneliti topik, membaca foto/video/dokumen, merangkum, membandingkan pilihan, dan memberi pendapat kedua. Bukan eksekutor file/kode; hasil riset diserahkan ke @Scout atau agent terkait untuk dieksekusi.", service: "deepseek"), Actor(
                id: "kimi", name: "Kimi",
                role: "Kimi AI", kind: "account",
                accountId: "kimi",
                job: "Riset & Multimodal: meneliti topik, membaca foto/video/dokumen, merangkum, membandingkan pilihan, dan memberi pendapat kedua. Bukan eksekutor file/kode; hasil riset diserahkan ke @Scout atau agent terkait untuk dieksekusi.", service: "kimi"), Actor(
                id: "qwen", name: "Qwen",
                role: "Qwen AI", kind: "account",
                accountId: "qwen",
                job: "Riset & Multimodal: meneliti topik, membaca foto/video/dokumen, merangkum, membandingkan pilihan, dan memberi pendapat kedua. Bukan eksekutor file/kode; hasil riset diserahkan ke @Scout atau agent terkait untuk dieksekusi.", service: "qwen"), Actor(
                id: "doubao", name: "Doubao",
                role: "Doubao AI", kind: "account",
                accountId: "doubao",
                job: "Riset & Multimodal: meneliti topik, membaca foto/video/dokumen, merangkum, membandingkan pilihan, dan memberi pendapat kedua. Bukan eksekutor file/kode; hasil riset diserahkan ke @Scout atau agent terkait untuk dieksekusi.", service: "doubao")]
            where !actors.contains(where: {
                $0.id == d.id }) {
                actors.append(d)
            }
            // Aktor OpenAI tersimpan lama yang
            // service/base/model-nya belum ada
            // dilengkapi; key dan aktor tersimpan
            // lain tidak diubah. Aktor API tidak
            // parkir: sisa URL webview lama (mis.
            // muse.ai) dibuang.
            for i in actors.indices {
                if actors[i].id == "openai",
                   actors[i].service == nil {
                    actors[i].service = "openai"
                }
                if actors[i].service == "openai" {
                    if (actors[i].apiBase ?? "")
                        .isEmpty {
                        actors[i].apiBase =
                            "https://api.openai.com/v1"
                    }
                    if (actors[i].apiModel ?? "")
                        .isEmpty {
                        actors[i].apiModel =
                            "gpt-4o-mini"
                    }
                }
            }
            for i in actors.indices
            where isAPIActor(actors[i]) {
                actors[i].parkedURL = nil
                actors[i].lastURL = nil
            }
        }
        if let data = defaults.data(forKey: "messages"),
           let saved = try? JSONDecoder().decode(
               [GroupMessage].self, from: data) {
            messages = saved
        }
        if let data = defaults.data(forKey: "topics"),
           let saved = try? JSONDecoder().decode(
               [Topic].self, from: data) { topics = saved }
        if let data = defaults.data(forKey: "tasks"),
           let saved = try? JSONDecoder().decode(
               [TaskItem].self, from: data) { tasks = saved }
        if let data = defaults.data(
            forKey: "permissionRequests"),
           let saved = try? JSONDecoder().decode(
               [PermissionRequest].self, from: data) {
            permissionRequests = saved
        }
        if let data = defaults.data(
            forKey: "permissionGrants"),
           let saved = try? JSONDecoder().decode(
               [PermissionGrant].self, from: data) {
            permissionGrants = saved
        }
        if let saved = defaults.string(forKey: "notes") {
            notes = saved
        }
    }
}

/// Wadah webview: WKWebView yang sama dipakai di tumpukan
/// tersembunyi dan sheet aktor. Wadah yang sedang tampil
/// selalu menarik webview kembali jadi anaknya, supaya
/// sesudah sheet ditutup webview tidak yatim/dibekukan iOS.
struct WebViewBox: UIViewRepresentable {
    let view: WKWebView
    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        attach(to: container)
        return container
    }
    func updateUIView(_ container: UIView, context: Context) {
        if view.superview !== container,
           container.window != nil {
            attach(to: container)
        }
    }
    private func attach(to container: UIView) {
        view.removeFromSuperview()
        view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(
                equalTo: container.leadingAnchor),
            view.trailingAnchor.constraint(
                equalTo: container.trailingAnchor),
            view.topAnchor.constraint(
                equalTo: container.topAnchor),
            view.bottomAnchor.constraint(
                equalTo: container.bottomAnchor),
        ])
    }
}

@main
struct MuseGroupApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}
