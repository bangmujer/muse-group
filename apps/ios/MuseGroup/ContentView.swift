import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var store = GroupStore()
    @State private var composer = ""
    @State private var selectedActor: Actor?
    @State private var showingGuide = false
    @State private var showingAddAccount = false
    @State private var showingAddAgent = false
    @State private var selectingChat = false
    @State private var selectedChat: Set<UUID> = []
    @State private var confirmClearChat = false
    @State private var pendingAttachment:
        RelayAttachment?
    @State private var photoItem: PhotosPickerItem?
    @State private var showingPhotoPicker = false
    @State private var showingFilePicker = false

    var body: some View {
        ZStack {
            // Jendela muse.ai tiap aktor tetap hidup di
            // hierarki walau sheet ditutup — WKWebView yang
            // dilepas dari layar dibekukan iOS, relay-nya mati.
            // zIndex di atas TabView: webview yang tertutup
            // total (occluded) ditidurkan WebKit sehingga
            // fokus/isi kolom relay gagal; opacity 0.01 di
            // lapisan atas membuatnya tetap dianggap tampil
            // tanpa terlihat mengganggu UI.
            // Aktor format OpenAI lewat API: tidak ada
            // webview tersembunyi untuknya.
            ForEach(store.actors.filter {
                !store.isAPIActor($0)
            }) { actor in
                WebViewBox(view: store.webView(for: actor))
                    .frame(width: 390, height: 700)
                    .opacity(0.001)
                    .allowsHitTesting(false)
                    .zIndex(10)
            }
            TabView {
            NavigationStack {
                VStack(spacing: 0) {
                    if !store.status.isEmpty {
                        Text(store.status)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(6)
                    }
                    Text("Total chat ini ≈\(store.messages.reduce(0) { $0 + mgTokens($1.text) }) token (estimasi)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 4)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(store.messages) { message in
                                HStack(alignment: .top,
                                       spacing: 10) {
                                    if selectingChat {
                                        Button {
                                            toggleChat(
                                                message.id)
                                        } label: {
                                            Image(systemName:
                                                selectedChat
                                                .contains(
                                                    message.id)
                                                ? "checkmark.circle.fill"
                                                : "circle")
                                                .font(.title3)
                                        }
                                    }
                                    if message.from != "Boss" {
                                        avatar(message.from)
                                    }
                                    VStack(alignment: .leading,
                                           spacing: 4) {
                                        Text(message.from)
                                            .font(.caption.bold())
                                            .foregroundStyle(
                                                .secondary)
                                        attachmentView(message)
                                        markdown(message.text)
                                        if let reactions =
                                            message.reactions,
                                           !reactions.isEmpty {
                                            Text(reactions
                                                .joined(
                                                    separator:
                                                        " "))
                                                .font(.caption)
                                        }
                                        if let pid =
                                            message.permissionId {
                                            PermissionCardView(
                                                store: store,
                                                permissionId: pid)
                                        }
                                        Text(mgStamp(message.at) +
                                             " · ≈\(mgTokens(message.text)) token")

                                            .font(.caption2)
                                            .foregroundStyle(
                                                message.from == "Boss"
                                                ? Color.white
                                                    .opacity(0.85)
                                                : Color.secondary)
                                    }
                                    .padding(12)
                                    .background(
                                        message.from == "Boss"
                                            ? AnyShapeStyle(
                                                Color.accentColor
                                                    .opacity(0.85))
                                            : AnyShapeStyle(
                                                .ultraThinMaterial),
                                        in: RoundedRectangle(
                                            cornerRadius: 20))
                                    .foregroundStyle(
                                        message.from == "Boss"
                                            ? Color.white
                                            : Color.primary)
                                    if message.from == "Boss" {
                                        Spacer(minLength: 40)
                                    }
                                }
                                .frame(maxWidth: .infinity,
                                       alignment:
                                        message.from == "Boss"
                                            ? .trailing
                                            : .leading)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    if selectingChat {
                                        toggleChat(message.id)
                                    }
                                }
                                .contextMenu {
                                    ForEach(
                                        ["👍","❤️","🔥","✅","👀"],
                                        id: \.self) { emoji in
                                        Button(emoji) {
                                            store.react(
                                                message,
                                                emoji: emoji)
                                        }
                                    }
                                    Button {
                                        composer =
                                            "> \(message.from): " +
                                            "\(String(message.text.prefix(80)))\n"
                                    } label: {
                                        Label("Balas kutip",
                                              systemImage:
                                                "arrowshape.turn.up.left")
                                    }
                                    Button {
                                        store.decisionToTasks(
                                            message)
                                    } label: {
                                        Label(
                                            "Jadikan tugas",
                                            systemImage:
                                                "checklist")
                                    }
                                }
                            }
                        }
                        .padding(12)
                        if !store.typing.isEmpty {
                            HStack(spacing: 10) {
                                avatar(store.typing[0])
                                TypingBubble(
                                    names: store.typing)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.bottom, 8)
                            .transition(.opacity)
                        }
                    }
                    .animation(.easeInOut(duration: 0.25),
                               value: store.typing)
                    .scrollDismissesKeyboard(.interactively)
                    .onTapGesture {
                        UIApplication.shared.sendAction(
                            #selector(
                                UIResponder.resignFirstResponder),
                            to: nil, from: nil, for: nil)
                    }
                    if selectingChat {
                        SelectionBar(
                            count: selectedChat.count,
                            total: store.messages.count,
                            onSelectAll: {
                                selectedChat = Set(
                                    store.messages
                                        .map { $0.id })
                            },
                            onCancel: {
                                selectingChat = false
                                selectedChat = []
                            },
                            onDelete: {
                                store.deleteMessages(
                                    selectedChat)
                                selectingChat = false
                                selectedChat = []
                            })
                    } else {
                    MentionBar(store: store,
                               composer: $composer)
                    if let pendingAttachment {
                        AttachmentChip(
                            attachment: pendingAttachment) {
                            self.pendingAttachment = nil
                        }
                    }
                    HStack(spacing: 10) {
                        Menu {
                            Button {
                                showingPhotoPicker = true
                            } label: {
                                Label("Foto & Video",
                                      systemImage:
                                        "photo.on.rectangle")
                            }
                            Button {
                                showingFilePicker = true
                            } label: {
                                Label("File (semua jenis)",
                                      systemImage: "doc")
                            }
                        } label: {
                            Image(systemName:
                                "plus.circle.fill")
                                .font(.system(size: 30))
                        }
                        TextField("Pesan grup… @agent, @akun, @all",
                                  text: $composer)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(.ultraThinMaterial,
                                        in: Capsule())
                            .overlay(Capsule().stroke(
                                .white.opacity(0.18)))
                        if store.busy {
                            Button {
                                store.cancelSend()
                            } label: {
                                Image(systemName: "stop.circle.fill")
                                    .font(.title2)
                            }
                        }
                        Button {
                            let text = composer
                            composer = ""
                            let attachment =
                                pendingAttachment
                            pendingAttachment = nil
                            store.send(
                                text,
                                attachment: attachment)
                        } label: {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 34))
                        }
                        .disabled(store.busy ||
                            (composer.isEmpty &&
                             pendingAttachment == nil))
                    }
                    .padding(12)
                    }
                }
                .navigationTitle("Muse Group")
                .toolbar {
                    Menu {
                        Button("Pilih pesan") {
                            selectingChat = true
                        }
                        Button("Hapus semua chat",
                               role: .destructive) {
                            confirmClearChat = true
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    Button("Panduan") { showingGuide = true }
                }
                .photosPicker(
                    isPresented: $showingPhotoPicker,
                    selection: $photoItem,
                    matching: .any(of: [.images,
                                         .videos]))
                .onChange(of: photoItem) { _, item in
                    guard let item else { return }
                    Task {
                        if item.supportedContentTypes
                            .contains(where: {
                                $0.conforms(to: .movie)
                            }),
                           let movie = try? await item
                            .loadTransferable(
                                type: PickedMovie.self),
                           let data = try? Data(
                               contentsOf: movie.url) {
                            pendingAttachment =
                                RelayAttachment(
                                    name: movie.url
                                        .lastPathComponent,
                                    mime: "video/mp4",
                                    data: data)
                        } else if let data = try? await item
                            .loadTransferable(
                                type: Data.self) {
                            pendingAttachment =
                                RelayAttachment(
                                    name: "foto.jpg",
                                    mime: "image/jpeg",
                                    data: data)
                        }
                        photoItem = nil
                    }
                }
                .fileImporter(
                    isPresented: $showingFilePicker,
                    allowedContentTypes: [.item]) {
                    result in
                    if let url = try? result.get() {
                        let scoped = url
                            .startAccessingSecurityScopedResource()
                        defer {
                            if scoped {
                                url.stopAccessingSecurityScopedResource()
                            }
                        }
                        if let data = try? Data(
                            contentsOf: url) {
                            let mime = UTType(
                                filenameExtension:
                                    url.pathExtension)?
                                .preferredMIMEType ??
                                "application/octet-stream"
                            pendingAttachment =
                                RelayAttachment(
                                    name: url.lastPathComponent,
                                    mime: mime, data: data)
                        }
                    }
                }
                .confirmationDialog(
                    "Hapus semua chat grup?",
                    isPresented: $confirmClearChat,
                    titleVisibility: .visible) {
                    Button("Hapus semua",
                           role: .destructive) {
                        store.deleteMessages(Set(
                            store.messages.map { $0.id }))
                    }
                }
            }
            .tabItem { Label("Chat", systemImage: "bubble.left.and.bubble.right") }

            DiscussionView(store: store)
                .tabItem { Label("Diskusi",
                                 systemImage: "bubble.left") }

            TasksView(store: store)
                .tabItem { Label("Tugas",
                                 systemImage: "checklist") }

            NavigationStack {
                List {
                    ForEach(store.actors.filter {
                        $0.kind == "account"
                    }) { account in
                        NavigationLink {
                            AccountDetailView(
                                store: store,
                                accountId: account.id)
                        } label: {
                            HStack(spacing: 12) {
                                avatar(account.name)
                                VStack(alignment: .leading,
                                       spacing: 2) {
                                    Text("@\(account.name)")
                                        .bold()
                                    Text(accountSummary(
                                        account))
                                        .font(.caption)
                                        .foregroundStyle(
                                            .secondary)
                                    if !agents(of: account)
                                        .isEmpty {
                                        Text(agents(of: account)
                                            .map {
                                                "@\($0.name)"
                                            }
                                            .joined(
                                                separator:
                                                    " · "))
                                            .font(.caption2)
                                            .foregroundStyle(
                                                .secondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
                .navigationTitle("Akun & Agent")
                .toolbar {
                    Menu {
                        Button("+ Tambah Aktor OpenAI") {
                            store.addOpenAI()
                        }
                        Button("+ Tambah Akun") {
                            showingAddAccount = true
                        }
                        Button("+ Tambah Agent (1 akun)") {
                            showingAddAgent = true
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .tabItem {
                Label("Kru", systemImage: "person.3")
            }
            .onChange(of: store.messages.count) { _, _ in
                hideKeyboard()
            }
                PluginCatalogView(store: store)
                    .tabItem { Label("Plugin",
                                     systemImage:
                                        "puzzlepiece.extension") }

                NotesView(store: store)
                    .tabItem { Label("Catatan",
                                     systemImage: "note.text") }
            }
        }
        .sheet(item: $selectedActor) { actor in
            ActorSheetView(store: store, actor: actor) {
                selectedActor = nil
            }
        }
        .sheet(isPresented: $showingGuide) {
            GuideView { showingGuide = false }
        }
        .sheet(isPresented: $showingAddAccount) {
            AddActorView(title: "Tambah Akun Muse",
                         isAgent: false, store: store) {
                showingAddAccount = false
            }
        }
        .sheet(isPresented: $showingAddAgent) {
            AddActorView(title: "Tambah Agent (1 akun)",
                         isAgent: true, store: store) {
                showingAddAgent = false
            }
        }
    }

    /// Avatar lingkaran gradasi indigo-cyan + inisial,
    /// titik status hijau di pojok.
    private func avatar(_ name: String) -> some View {
        ActorAvatarView(
            name: name,
            online: store.online.contains(name),
            thumb: store.actors.first {
                $0.name == name
            }?.avatarThumb)
    }

    @ViewBuilder
    private func attachmentView(
        _ message: GroupMessage) -> some View {
        if let thumb = message.attachmentThumb,
           let data = Data(base64Encoded: thumb),
           let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 240, maxHeight: 240)
                .clipShape(RoundedRectangle(
                    cornerRadius: 14))
        } else if let name = message.attachmentName {
            Label(name, systemImage: "paperclip")
                .font(.caption.bold())
        }
    }

    private func toggleChat(_ id: UUID) {
        if selectedChat.contains(id) {
            selectedChat.remove(id)
        } else {
            selectedChat.insert(id)
        }
    }

    private func agents(of account: Actor) -> [Actor] {
        store.actors.filter {
            $0.kind == "agent" &&
            $0.accountId == account.id
        }
    }

    private func accountSummary(
        _ account: Actor) -> String {
        let list = agents(of: account)
        if store.isAPIActor(account) {
            return "\(account.role) · API · " +
                store.apiStatusText(account) +
                " · \(list.count) agent"
        }
        let parked = list.filter {
            store.isParked($0)
        }.count
        var text = "\(account.role) · akun Muse · " +
            "\(list.count) agent"
        if !list.isEmpty {
            text += " · parkir \(parked)/\(list.count)"
        }
        return text
    }

    /// Markdown dasar: blok kode, judul, tebal/miring via
    /// AttributedString, tabel ditampilkan monospace bergaris.
    @ViewBuilder
    private func markdown(_ text: String) -> some View {
        MarkdownView(text: text)
    }
}

struct AddActorView: View {
    let title: String
    let isAgent: Bool
    @ObservedObject var store: GroupStore
    var presetAccountId: String = ""
    let onClose: () -> Void
    @State private var name = ""
    @State private var role = ""
    @State private var persona = ""
    @State private var accountId = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nama (untuk @mention)", text: $name)
                TextField("Peran", text: $role)
                if isAgent {
                    TextField("Persona/tugas", text: $persona)
                    Picker("Di akun", selection: $accountId) {
                        ForEach(store.actors.filter {
                            $0.kind == "account"
                        }) { account in
                            Text(account.name).tag(account.id)
                        }
                    }
                }
                Text(isAgent
                    ? (store.actors.first {
                            $0.id == accountId
                        }.map { store.isAPIActor($0) }
                        == true
                        ? "Agent di akun API memakai " +
                          "base URL/API key/model akunnya; " +
                          "tanpa login/parkir."
                        : "Agent berbagi login akunnya, " +
                          "chatnya sendiri.")
                    : "Pemilik akun login sendiri di jendelanya. " +
                      "Aplikasi tidak melihat password.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .navigationTitle(title)
            .onAppear {
                if accountId.isEmpty {
                    accountId = presetAccountId
                }
            }
            .toolbar {
                Button("Batal") { onClose() }
                Button("Tambah") {
                    if isAgent {
                        store.addAgent(
                            name: name,
                            role: role.isEmpty ? "Anggota tim" : role,
                            persona: persona,
                            accountId: accountId.isEmpty
                                ? (store.actors.first {
                                    $0.kind == "account" }?.id ?? "")
                                : accountId)
                    } else {
                        store.addAccount(
                            name: name,
                            role: role.isEmpty ? "Anggota" : role)
                    }
                    onClose()
                }
                .disabled(name.isEmpty)
            }
        }
    }
}

struct GuideView: View {
    let onClose: () -> Void
    private let sections: [(String, String)] = [
        ("Konsep", "Muse Group menghubungkan banyak akun Muse " +
            "asli dalam satu grup. Tiap akun login sendiri di " +
            "slotnya; aplikasi tidak pernah melihat password."),
        ("1. Tambah akun", "Tab Akun → + → Tambah Akun. Pemilik " +
            "login di jendela akunnya dan membuka side chat " +
            "khusus grup."),
        ("2. Satu akun banyak agent", "+ Tambah Agent (1 akun): " +
            "nama, peran, persona. Contoh @Arsitek, @Engineer, @QA."),
        ("3. Parkir tiap agent", "Tiap agent wajib parkir " +
            "di side chat-nya sendiri, bukan obrolan utama. " +
            "Tab Kru → agent → buat/buka side chat khusus " +
            "grup → tap Parkir di chat ini. Relay hanya " +
            "kirim ke URL parkir itu dan menolak obrolan " +
            "utama."),
        ("4. Chat grup", "@nama membangunkan satu akun/agent, " +
            "@all semua. Balasan yang men-@ anggota lain " +
            "diteruskan router anti-loop."),
        ("5. Keamanan", "Semua sesi akun tersimpan di perangkat " +
            "ini — perlakukan seperti perangkat bersama yang " +
            "dipercaya."),
        ("6. Aktor API OpenAI", "@OpenAI (dan OpenAI2/3 dari " +
            "Kru → + Tambah Aktor OpenAI) tidak login/parkir: " +
            "isi base URL, API key, dan model lewat Atur API " +
            "di tab Kru. Key tersimpan hanya di perangkat ini " +
            "dan tidak dikirim ke chat grup."),
    ]
    var body: some View {
        NavigationStack {
            List(sections, id: \.0) { title, body in
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).bold()
                    Text(body).font(.subheadline)
                }
                .padding(.vertical, 4)
            }
            .navigationTitle("Panduan Muse Group")
            .toolbar { Button("Tutup") { onClose() } }
        }
    }
}

/// Gelembung "sedang mengetik" dengan titik beranimasi.
struct TypingBubble: View {
    let names: [String]
    @State private var phase = 0
    var body: some View {
        HStack(spacing: 8) {
            Text(names.joined(separator: ", ") +
                 " sedang mengetik")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .fill(.secondary)
                        .frame(width: 6, height: 6)
                        .opacity(phase == i ? 1 : 0.3)
                        .scaleEffect(phase == i ? 1.25 : 1)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .onAppear {
            Timer.scheduledTimer(withTimeInterval: 0.35,
                                 repeats: true) { _ in
                withAnimation(.easeInOut(duration: 0.3)) {
                    phase = (phase + 1) % 3
                }
            }
        }
    }
}

/// Jendela muse.ai satu aktor + tombol parkir side chat.
/// Aktor format OpenAI tidak punya jendela/parkir:
/// sheet-nya adalah editor base URL/API key/model.
struct ActorSheetView: View {
    @ObservedObject var store: GroupStore
    let actor: Actor
    let onClose: () -> Void
    @State private var parkMessage = ""
    @State private var showParkMessage = false
    @State private var parking = false
    private var current: Actor {
        store.actors.first { $0.id == actor.id } ?? actor
    }
    var body: some View {
        if store.isAPIActor(current) {
            ApiEditView(store: store, actor: current) {
                onClose()
            }
        } else {
        NavigationStack {
            WebViewBox(view: store.webView(for: actor))
                .navigationTitle(actor.name)
                .toolbar {
                    Button("Tutup") { onClose() }
                }
                .safeAreaInset(edge: .bottom) {
                    VStack(spacing: 6) {
                        Text(store.isParked(current)
                            ? "Terparkir di side chat " +
                              "grup ✓ — relay hanya " +
                              "kirim ke chat ini."
                            : "Belum parkir: buat/buka " +
                              "side chat khusus grup " +
                              "di atas, lalu parkir. " +
                              "Relay tidak akan masuk " +
                              "obrolan utama.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button {
                            parking = true
                            Task {
                                parkMessage = await store
                                    .parkOrCreateSideChat(
                                        actor)
                                parking = false
                                showParkMessage = true
                            }
                        } label: {
                            Label(parking
                                    ? "Memarkir…"
                                    : "Parkir di chat ini",
                                  systemImage: "pin.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(parking)
                    }
                    .padding(12)
                    .background(.ultraThinMaterial)
                }
                .alert("Parkir @\(actor.name)",
                       isPresented: $showParkMessage) {
                    Button("Oke") {}
                } message: {
                    Text(parkMessage)
                }
        }
        }
    }
}

/// Detail satu akun: ketua/koordinator di atas, semua
/// agent milik akun itu di bawahnya. Ketuk agent untuk
/// membuka jendela + parkir side chat-nya.
struct AccountDetailView: View {
    @ObservedObject var store: GroupStore
    let accountId: String
    @State private var selectedActor: Actor?
    @State private var showingAddAgent = false
    @State private var editingJob: Actor?
    @State private var editingDocs: Actor?
    @State private var editingAPI: Actor?
    @State private var photoActor: Actor?
    @State private var photoItem: PhotosPickerItem?
    @State private var fixMessage = ""
    @State private var showFixMessage = false
    var body: some View {
        List {
            if let account = account {
                Section {
                    Button {
                        selectedActor = account
                    } label: {
                        HStack(spacing: 12) {
                            ActorAvatarView(
                                name: account.name,
                                online: store.online
                                    .contains(account.name),
                                thumb: account.avatarThumb)
                            VStack(alignment: .leading,
                                   spacing: 2) {
                                Text("@\(account.name)")
                                    .bold()
                                Toggle("", isOn: Binding(
                                    get: {
                                        account.enabled != false
                                    },
                                    set: {
                                        store.setEnabled(
                                            account, $0)
                                    }))
                                    .labelsHidden()
                                Text(store.isAPIActor(account)
                                     ? "\(account.role) · " +
                                       "ketua akun · aktor " +
                                       "API · ketuk untuk " +
                                       "atur API"
                                     : "\(account.role) · " +
                                       "ketua akun · ketuk " +
                                       "untuk buka jendela")
                                    .font(.caption)
                                    .foregroundStyle(
                                        .secondary)
                                Text("Job: " +
                                     store.jobText(account))
                                    .font(.caption2)
                                    .foregroundStyle(
                                        .secondary)
                                    .lineLimit(2)
                                if store.isAPIActor(account) {
                                    Text(store.health[
                                            account.id] ??
                                         store.apiStatusText(
                                            account))
                                        .font(.caption2.bold())
                                        .foregroundStyle(
                                            .secondary)
                                }
                            }
                        }
                    }
                    HStack(spacing: 16) {
                        Button {
                            editingJob = account
                        } label: {
                            Label("Atur job",
                                  systemImage: "briefcase")
                        }
                        if store.isAPIActor(account) {
                            Button {
                                editingAPI = account
                            } label: {
                                Label(
                                    store.hasAPIKey(account)
                                        ? "Atur API"
                                        : "Atur API (key " +
                                          "belum diisi)",
                                    systemImage: "key.fill")
                            }
                            Text("API key tersimpan " +
                                 "di perangkat ini")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Foto otomatis dimatikan")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Akun")
                }
                Section {
                    if agents.isEmpty {
                        Text("Belum ada agent di akun " +
                             "ini. Tambah agent supaya " +
                             "akun ini punya tim sendiri.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(agents) { agent in
                        Button {
                            selectedActor = agent
                        } label: {
                            HStack(spacing: 12) {
                                ActorAvatarView(
                                    name: agent.name,
                                    online: store.online
                                        .contains(
                                            agent.name),
                                    thumb: agent.avatarThumb)
                                VStack(alignment: .leading,
                                       spacing: 2) {
                                    Text("@\(agent.name)")
                                        .bold()
                                    Text("\(agent.role) · " +
                                        (store.isAPIActor(agent)
                                            ? "aktor API · " +
                                              store.apiStatusText(
                                                agent)
                                            : store.isParked(agent)
                                                ? "parkir side " +
                                                  "chat ✓"
                                                : "belum parkir ⚠️"))
                                        .font(.caption)
                                        .foregroundStyle(
                                            .secondary)
                                    Text("Job: " +
                                         store.jobText(agent))
                                        .font(.caption2)
                                        .foregroundStyle(
                                            .secondary)
                                        .lineLimit(2)
                                    Text(store.health[agent.id]
                                        ?? "status siap: " +
                                           "memeriksa…")
                                        .font(.caption2.bold())
                                        .foregroundStyle(
                                            .secondary)
                                }
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: {
                                        agent.enabled != false
                                    },
                                    set: {
                                        store.setEnabled(
                                            agent, $0)
                                    }))
                                    .labelsHidden()
                                if store.isAPIActor(agent) {
                                    // Agent API: atur key
                                    // akunnya, bukan
                                    // perbaiki/parkir.
                                    Button {
                                        editingAPI = agent
                                    } label: {
                                        Image(systemName:
                                            "key.fill")
                                            .font(.title3)
                                    }
                                    .buttonStyle(.plain)
                                } else {
                                    Button {
                                        Task {
                                            fixMessage =
                                                await store
                                                    .fixAgent(agent)
                                            showFixMessage = true
                                        }
                                    } label: {
                                        Image(systemName:
                                            "wrench.and.screwdriver.circle")
                                            .font(.title3)
                                    }
                                    .buttonStyle(.plain)
                                }
                                Button {
                                    photoActor = agent
                                } label: {
                                    Image(systemName:
                                        "camera.circle")
                                        .font(.title3)
                                }
                                .buttonStyle(.plain)
                                Button {
                                    editingDocs = agent
                                } label: {
                                    Image(systemName:
                                        "doc.text.circle")
                                        .font(.title3)
                                }
                                .buttonStyle(.plain)
                                Button {
                                    editingJob = agent
                                } label: {
                                    Image(systemName:
                                        "briefcase.circle")
                                        .font(.title3)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .swipeActions {
                            Button("Hapus",
                                   role: .destructive) {
                                store.remove(agent)
                            }
                        }
                    }
                    Text("Muse Group versi 1.0.81")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Button {
                        showingAddAgent = true
                    } label: {
                        Label(
                            "Tambah agent di akun ini",
                            systemImage: "plus.circle")
                    }
                } header: {
                    Text("Agent @\(account.name) " +
                         "(\(agents.count))")
                }
                if !grants.isEmpty {
                    Section {
                        ForEach(grants) { grant in
                            HStack {
                                VStack(
                                    alignment: .leading) {
                                    Text("@\(grant.actorName)")
                                        .bold()
                                    Text(grant.what)
                                        .font(.caption)
                                        .foregroundStyle(
                                            .secondary)
                                }
                                Spacer()
                                Button("Cabut",
                                       role: .destructive) {
                                    store.revokeGrant(grant)
                                }
                                .font(.caption)
                            }
                        }
                    } header: {
                        Text("Izin berbagi selamanya")
                    }
                }
            }
        }
        .navigationTitle(account.map {
            "@\($0.name)"
        } ?? "Akun")
        .sheet(item: $selectedActor) { actor in
            ActorSheetView(store: store, actor: actor) {
                selectedActor = nil
            }
        }
        .sheet(isPresented: $showingAddAgent) {
            AddActorView(
                title: "Tambah Agent (1 akun)",
                isAgent: true, store: store,
                presetAccountId: accountId) {
                showingAddAgent = false
            }
        }
        .task {
            if let account { await store.refreshHealth(account) }
            for agent in agents {
                await store.refreshHealth(agent)
            }
        }
        .alert("Perbaiki agent",
               isPresented: $showFixMessage) {
            Button("Oke") {}
        } message: {
            Text(fixMessage)
        }
        .sheet(item: $editingJob) { actor in
            JobEditView(store: store, actor: actor) {
                editingJob = nil
            }
        }
        .sheet(item: $editingDocs) { actor in
            DocsEditView(store: store, actor: actor) {
                editingDocs = nil
            }
        }
        .sheet(item: $editingAPI) { actor in
            ApiEditView(store: store, actor: actor) {
                editingAPI = nil
            }
        }
        .photosPicker(
            isPresented: Binding(
                get: { photoActor != nil },
                set: { if !$0 { photoActor = nil } }),
            selection: $photoItem,
            matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item, let actor = photoActor
            else { return }
            Task {
                if let data = try? await item
                    .loadTransferable(type: Data.self) {
                    store.setAvatar(actor, data: data)
                }
                photoItem = nil
                photoActor = nil
            }
        }
    }

    private var account: Actor? {
        store.actors.first { $0.id == accountId }
    }
    private var agents: [Actor] {
        store.actors.filter {
            $0.kind == "agent" &&
            $0.accountId == accountId
        }
    }
    private var grants: [PermissionGrant] {
        let ids = Set([accountId] + agents.map { $0.id })
        return store.permissionGrants.filter {
            ids.contains($0.actorId)
        }
    }
}

/// Atur job description satu agent/akun.
struct JobEditView: View {
    @ObservedObject var store: GroupStore
    let actor: Actor
    let onClose: () -> Void
    @State private var job = ""
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $job)
                        .frame(minHeight: 140)
                } header: {
                    Text("Job @\(actor.name)")
                } footer: {
                    Text("Agent hanya mengerjakan sesuai " +
                         "job ini. Di luar job atau belum " +
                         "bisa, dia wajib minta bantuan " +
                         "agent lain lewat @nama, bukan " +
                         "asal mengerjakan.")
                }
            }
            .navigationTitle("Atur Job")
            .onAppear { job = store.jobText(actor) }
            .toolbar {
                Button("Batal") { onClose() }
                Button("Simpan") {
                    store.setJob(actor, job: job)
                    onClose()
                }
                .disabled(job.isEmpty)
            }
        }
    }
}

/// Editor aktor format OpenAI: base URL, API key
/// (SecureField, tersembunyi), dan model. Disimpan ke
/// akun aktor di perangkat ini saja lewat setAPI;
/// agent di bawah akun OpenAI mengedit key akunnya.
/// Key tidak pernah masuk chat/log.
struct ApiEditView: View {
    @ObservedObject var store: GroupStore
    let actor: Actor
    let onClose: () -> Void
    @State private var base = ""
    @State private var key = ""
    @State private var model = ""
    private var account: Actor {
        store.account(of: actor)
    }
    private var baseValid: Bool {
        let trimmed = base.trimmingCharacters(
            in: .whitespaces)
        return trimmed.hasPrefix("https://") &&
            URL(string: trimmed)?.host != nil
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Base URL (https://…)",
                              text: $base)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(
                            .never)
                        .autocorrectionDisabled()
                    SecureField("API key", text: $key)
                        .textInputAutocapitalization(
                            .never)
                        .autocorrectionDisabled()
                    TextField("Model", text: $model)
                        .textInputAutocapitalization(
                            .never)
                        .autocorrectionDisabled()
                    if !baseValid {
                        Text("Base URL wajib https:// " +
                             "(mis. " +
                             "https://api.openai.com/v1).")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    Text("Status tersimpan: " +
                         store.apiStatusText(actor))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("API @\(account.name)")
                } footer: {
                    Text("POST {base}/chat/completions. " +
                         "Base URL, API key, dan model " +
                         "tersimpan hanya di perangkat " +
                         "ini dan tidak dikirim ke chat " +
                         "grup. Aktor API tidak login/" +
                         "parkir." +
                         "")
                }
            }
            .navigationTitle("Atur API")
            .onAppear {
                let current = store.actors.first {
                    $0.id == account.id
                } ?? account
                base = store.apiBase(of: actor)
                key = current.apiKey ?? ""
                let savedModel = (current.apiModel ?? "")
                    .trimmingCharacters(in: .whitespaces)
                model = savedModel.isEmpty
                    ? "gpt-4o-mini" : savedModel
            }
            .toolbar {
                Button("Batal") { onClose() }
                Button("Simpan") {
                    store.setAPI(actor, base: base,
                                 key: key, model: model)
                    onClose()
                }
                .disabled(!baseValid)
            }
        }
    }
}

/// Avatar foto manual / akun, atau gradasi + inisial,
/// plus titik online. Dipakai lintas tampilan.
struct ActorAvatarView: View {
    let name: String
    let online: Bool
    var thumb: String? = nil
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let thumb,
               let data = Data(base64Encoded: thumb),
               let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 38, height: 38)
                    .clipShape(Circle())
            } else {
                Circle()
                    .fill(LinearGradient(
                        colors: [.indigo, .cyan],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing))
                    .frame(width: 38, height: 38)
                    .overlay(
                        Text(String(name.prefix(1))
                            .uppercased())
                            .font(.headline.bold())
                            .foregroundStyle(.white))
            }
            Circle()
                .fill(online ? Color.green : Color.gray)
                .frame(width: 11, height: 11)
                .overlay(Circle().stroke(
                    .background, lineWidth: 2))
        }
    }
}

/// Video dari galeri foto.
struct PickedMovie: Transferable {
    let url: URL
    static var transferRepresentation:
        some TransferRepresentation {
        FileRepresentation(contentType: .movie) {
            movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let copy = FileManager.default
                .temporaryDirectory
                .appendingPathComponent(
                    received.file.lastPathComponent)
            try? FileManager.default.removeItem(at: copy)
            try FileManager.default.copyItem(
                at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

/// Chip lampiran menunggu terkirim di atas composer.
struct AttachmentChip: View {
    let attachment: RelayAttachment
    let onRemove: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            if let thumb = GroupStore
                .thumbnailBase64(attachment),
               let data = Data(base64Encoded: thumb),
               let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(
                        cornerRadius: 10))
                    .overlay {
                        if attachment.mime
                            .hasPrefix("video/") {
                            Image(systemName:
                                "play.circle.fill")
                                .foregroundStyle(.white)
                        }
                    }
            } else {
                Image(systemName: "doc.fill")
                    .font(.title2)
            }
            VStack(alignment: .leading) {
                Text(attachment.name)
                    .font(.caption.bold())
                    .lineLimit(1)
                Text(ByteCountFormatter.string(
                    fromByteCount: Int64(
                        attachment.data.count),
                    countStyle: .file))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                onRemove()
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
    }
}

/// Kartu izin berbagi di chat grup: pemilik tap
/// Izinkan Sekali / Izinkan Selamanya / Tolak.
struct PermissionCardView: View {
    @ObservedObject var store: GroupStore
    let permissionId: UUID
    var body: some View {
        if let request = store.permissionRequests
            .first(where: { $0.id == permissionId }) {
            VStack(alignment: .leading, spacing: 8) {
                Label("Izin berbagi",
                      systemImage: "lock.shield")
                    .font(.caption.bold())
                Text("@\(request.actorName) mau " +
                     "membagikan ke grup: " +
                     "\(request.what)")
                    .font(.subheadline)
                if let decision = request.decision {
                    Text(decision == "sekali"
                        ? "✓ Diizinkan sekali"
                        : decision == "selamanya"
                            ? "✓ Diizinkan selamanya"
                            : "✗ Ditolak")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 8) {
                        Button("Izinkan Sekali") {
                            store.decidePermission(
                                request,
                                decision: "sekali")
                        }
                        .buttonStyle(.borderedProminent)
                        Button("Selamanya") {
                            store.decidePermission(
                                request,
                                decision: "selamanya")
                        }
                        .buttonStyle(.bordered)
                        Button("Tolak",
                               role: .destructive) {
                            store.decidePermission(
                                request,
                                decision: "tolak")
                        }
                        .buttonStyle(.bordered)
                    }
                    .font(.caption)
                }
            }
            .padding(12)
            .background(.ultraThinMaterial,
                        in: RoundedRectangle(
                            cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16)
                .stroke(.orange.opacity(0.5)))
        }
    }
}

/// Autocomplete @mention: ketik @ di composer,
/// muncul pilihan agent/akun + @all, filter mengikuti
/// huruf sesudah @, tap menyisipkan @Nama.
struct MentionBar: View {
    @ObservedObject var store: GroupStore
    @Binding var composer: String
    var pool: [Actor]? = nil
    var body: some View {
        if let query = mentionQuery {
            ScrollView(.horizontal,
                       showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(candidates(query)) { actor in
                        Button {
                            insert(actor.name)
                        } label: {
                            HStack(spacing: 6) {
                                ActorAvatarView(
                                    name: actor.name,
                                    online: store.online
                                        .contains(
                                            actor.name),
                                    thumb: actor
                                        .avatarThumb)
                                    .scaleEffect(0.7)
                                    .frame(width: 28,
                                           height: 28)
                                VStack(
                                    alignment: .leading,
                                    spacing: 0) {
                                    Text("@\(actor.name)")
                                        .font(.caption
                                            .bold())
                                    Text(actor.role)
                                        .font(.caption2)
                                        .foregroundStyle(
                                            .secondary)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                .ultraThinMaterial,
                                in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    if "all".hasPrefix(query) ||
                        query.isEmpty {
                        Button {
                            insert("all")
                        } label: {
                            Label("@all — semua",
                                  systemImage:
                                    "person.3.fill")
                                .font(.caption.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    Color.accentColor
                                        .opacity(0.2),
                                    in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
        }
    }

    private var mentionQuery: String? {
        guard let token = composer
            .split(separator: " ",
                   omittingEmptySubsequences: false)
            .last,
              token.hasPrefix("@"),
              !token.contains("\n")
        else { return nil }
        return String(token.dropFirst()).lowercased()
    }

    private func candidates(
        _ query: String) -> [Actor] {
        (pool ?? store.actors).filter {
            query.isEmpty ||
            $0.name.lowercased().hasPrefix(query)
        }
    }

    private func insert(_ name: String) {
        var parts = composer.split(
            separator: " ",
            omittingEmptySubsequences: false)
            .map(String.init)
        if !parts.isEmpty { parts.removeLast() }
        parts.append("@\(name)")
        composer = parts.joined(separator: " ") + " "
    }
}

/// Chip centang peserta forum diskusi per topik.
struct ParticipantChips: View {
    @ObservedObject var store: GroupStore
    @Binding var selected: Set<String>
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(store.actors) { actor in
                    Button {
                        if selected.contains(actor.id) {
                            selected.remove(actor.id)
                        } else {
                            selected.insert(actor.id)
                        }
                    } label: {
                        Label(
                            "@\(actor.name)",
                            systemImage: selected
                                .contains(actor.id)
                                ? "checkmark.circle.fill"
                                : "circle")
                            .font(.caption)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                selected.contains(actor.id)
                                    ? AnyShapeStyle(
                                        Color.accentColor
                                            .opacity(0.2))
                                    : AnyShapeStyle(
                                        .ultraThinMaterial),
                                in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
        }
    }
}

/// Bilah pilih-banyak: pilih semua, batal, hapus terpilih.
struct SelectionBar: View {
    let count: Int
    let total: Int
    let onSelectAll: () -> Void
    let onCancel: () -> Void
    let onDelete: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Button(count == total && total > 0
                    ? "Semua terpilih" : "Pilih semua") {
                onSelectAll()
            }
            Spacer()
            Button("Batal") { onCancel() }
            Button(role: .destructive) {
                onDelete()
            } label: {
                Label("Hapus (\(count))",
                      systemImage: "trash")
            }
            .disabled(count == 0)
        }
        .padding(12)
        .background(.ultraThinMaterial)
    }
}

/// Tab Diskusi: topik terpisah dari chat utama, tiap
/// topik bisa diklik dan punya chat sendiri.
struct DiscussionView: View {
    @ObservedObject var store: GroupStore
    @State private var newTitle = ""
    @State private var selecting = false
    @State private var selected: Set<UUID> = []
    @State private var newParticipants: Set<String> = []
    var body: some View {
        NavigationStack {
            VStack {
                if store.topics.isEmpty {
                    ContentUnavailableView(
                        "Belum ada topik diskusi",
                        systemImage: "bubble.left",
                        description: Text(
                            "Pisahkan bahasan panjang dari " +
                            "chat utama: satu topik, " +
                            "satu keputusan."))
                } else {
                    List(selection: selecting
                            ? $selected : nil) {
                        ForEach(sortedTopics) { topic in
                            NavigationLink {
                                TopicChatView(store: store,
                                              topicId: topic.id,
                                              title: topic.title)
                            } label: {
                                VStack(alignment: .leading,
                                       spacing: 4) {
                                    Text(topic.title).bold()
                                    if let last =
                                        topic.messages.last {
                                        Text("\(last.from): " +
                                             "\(last.text)")
                                            .font(.caption)
                                            .foregroundStyle(
                                                .secondary)
                                            .lineLimit(2)
                                    } else {
                                        Text("Belum ada pesan — " +
                                             "ketuk untuk mulai")
                                            .font(.caption)
                                            .foregroundStyle(
                                                .secondary)
                                    }
                                    Text("\(topic.messages.count) " +
                                         "pesan · " +
                                         (topic.participantIds.isEmpty
                                            ? "semua peserta"
                                            : "\(topic.participantIds.count) peserta") +
                                         " · " +
                                         mgStamp(lastDate(topic)))
                                        .font(.caption2)
                                        .foregroundStyle(
                                            .secondary)
                                }
                                .padding(.vertical, 4)
                            }
                            .swipeActions {
                                Button("Hapus",
                                       role: .destructive) {
                                    store.deleteTopic(topic)
                                }
                            }
                            .tag(topic.id)
                        }
                    }
                    .environment(\.editMode, .constant(
                        selecting ? .active : .inactive))
                }
                if selecting {
                    SelectionBar(
                        count: selected.count,
                        total: store.topics.count,
                        onSelectAll: {
                            selected = Set(
                                store.topics.map { $0.id })
                        },
                        onCancel: {
                            selecting = false
                            selected = []
                        },
                        onDelete: {
                            store.deleteTopics(selected)
                            selecting = false
                            selected = []
                        })
                } else {
                VStack(spacing: 8) {
                    Text(newParticipants.isEmpty
                        ? "Peserta forum: semua agent " +
                          "(centang untuk memilih)"
                        : "Peserta forum: " +
                          "\(newParticipants.count) terpilih")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    ParticipantChips(
                        store: store,
                        selected: $newParticipants)
                    HStack {
                        TextField("Topik baru…",
                                  text: $newTitle)
                            .textFieldStyle(.roundedBorder)
                        Button("+ Topik baru") {
                            store.addTopic(
                                newTitle,
                                participantIds: Array(
                                    newParticipants))
                            newTitle = ""
                            newParticipants = []
                        }
                        .disabled(newTitle.isEmpty)
                    }
                    .padding(.horizontal, 12)
                }
                .padding(.vertical, 12)
                }
            }
            .navigationTitle("Diskusi")
            .toolbar {
                if !store.topics.isEmpty {
                    Button(selecting ? "Selesai"
                                     : "Pilih") {
                        selecting.toggle()
                        if !selecting { selected = [] }
                    }
                }
            }
        }
    }

    private var sortedTopics: [Topic] {
        store.topics.sorted {
            lastDate($0) > lastDate($1)
        }
    }
    private func lastDate(_ topic: Topic) -> Date {
        topic.messages.last?.at ?? topic.at
    }
}

/// Chat khusus satu topik diskusi. Relay @nama/@all sama
/// seperti chat utama, balasan masuk ke topik ini saja.
struct TopicChatView: View {
    @ObservedObject var store: GroupStore
    let topicId: UUID
    let title: String
    @State private var composer = ""
    @State private var selecting = false
    @State private var selected: Set<UUID> = []
    @State private var editingParticipants = false
    @State private var participantSelection:
        Set<String> = []
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(participantNames)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Button("Peserta") {
                    participantSelection = Set(
                        topic?.participantIds ?? [])
                    editingParticipants = true
                }
                .font(.caption)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            if !store.status.isEmpty {
                Text(store.status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(6)
            }
            ScrollView {
                LazyVStack(alignment: .leading,
                           spacing: 10) {
                    if messages.isEmpty {
                        Text("Topik \(title) — mulai " +
                             "diskusi di sini. Sebut " +
                             "@nama atau @all untuk " +
                             "membangunkan agent.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(12)
                    }
                    ForEach(messages) { message in
                        HStack(alignment: .top, spacing: 8) {
                            if selecting {
                                Button {
                                    toggle(message.id)
                                } label: {
                                    Image(systemName:
                                        selected.contains(
                                            message.id)
                                        ? "checkmark.circle.fill"
                                        : "circle")
                                        .font(.title3)
                                }
                            }
                            VStack(alignment: .leading) {
                                MessageBubbleView(
                                    message: message,
                                    online: store.online
                                        .contains(
                                            message.from),
                                    thumb: store.actors
                                        .first {
                                            $0.name ==
                                                message.from
                                        }?.avatarThumb)
                                if let pid =
                                    message.permissionId {
                                    PermissionCardView(
                                        store: store,
                                        permissionId: pid)
                                }
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if selecting {
                                toggle(message.id)
                            }
                        }
                        .contextMenu {
                            ForEach(["👍","❤️","🔥","✅","👀"],
                                    id: \.self) { emoji in
                                Button(emoji) {
                                    store.react(
                                        message, emoji: emoji,
                                        topicId: topicId)
                                }
                            }
                            Button {
                                composer =
                                    "> \(message.from): " +
                                    "\(String(message.text.prefix(80)))\n"
                            } label: {
                                Label("Balas kutip",
                                      systemImage:
                                        "arrowshape.turn.up.left")
                            }
                            Button {
                                store.decisionToTasks(message)
                            } label: {
                                Label("Keputusan jadi tugas",
                                      systemImage: "checklist")
                            }
                        }
                    }
                    if !store.typing.isEmpty {
                        TypingBubble(names: store.typing)
                    }
                }
                .padding(12)
            }
            .scrollDismissesKeyboard(.interactively)
            MentionBar(
                store: store, composer: $composer,
                pool: (topic?.participantIds.isEmpty
                    ?? true) ? nil
                    : store.actors.filter {
                        topic?.participantIds
                            .contains($0.id) ?? false
                    })
            if selecting {
                SelectionBar(
                    count: selected.count,
                    total: messages.count,
                    onSelectAll: {
                        selected = Set(
                            messages.map { $0.id })
                    },
                    onCancel: {
                        selecting = false
                        selected = []
                    },
                    onDelete: {
                        store.deleteTopicMessages(
                            topicId, ids: selected)
                        selecting = false
                        selected = []
                    })
            } else {
            HStack(spacing: 10) {
                TextField("Pesan diskusi… @agent, @all",
                          text: $composer)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(.ultraThinMaterial,
                                in: Capsule())
                if store.busy {
                    Button {
                        store.cancelSend()
                    } label: {
                        Image(systemName:
                            "stop.circle.fill")
                            .font(.title2)
                    }
                }
                Button {
                    let text = composer
                    composer = ""
                    store.send(text, topicId: topicId)
                } label: {
                    Image(systemName:
                        "arrow.up.circle.fill")
                        .font(.system(size: 34))
                }
                .disabled(store.busy || composer.isEmpty)
            }
            .padding(12)
            }
        }
        .toolbar {
            Menu {
                Button("Pilih pesan") {
                    selecting = true
                }
                Button("Hapus semua pesan topik",
                       role: .destructive) {
                    store.deleteTopicMessages(
                        topicId,
                        ids: Set(messages.map { $0.id }))
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $editingParticipants) {
            NavigationStack {
                VStack(spacing: 16) {
                    Text("Pilih agent/akun yang masuk " +
                         "forum topik ini. Kosong = " +
                         "semua. @all hanya membangunkan " +
                         "peserta terpilih.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal)
                    ParticipantChips(
                        store: store,
                        selected: $participantSelection)
                    Spacer()
                }
                .padding(.top)
                .navigationTitle("Peserta Diskusi")
                .toolbar {
                    Button("Batal") {
                        editingParticipants = false
                    }
                    Button("Simpan") {
                        store.setParticipants(
                            topicId,
                            ids: Array(
                                participantSelection))
                        editingParticipants = false
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private var messages: [GroupMessage] {
        store.topicMessages(topicId)
    }
    private var topic: Topic? {
        store.topics.first { $0.id == topicId }
    }
    private var participantNames: String {
        let ids = topic?.participantIds ?? []
        if ids.isEmpty { return "Peserta: semua agent" }
        let names = store.actors
            .filter { ids.contains($0.id) }
            .map { "@\($0.name)" }
            .joined(separator: " · ")
        return "Peserta: \(names)"
    }
    private func toggle(_ id: UUID) {
        if selected.contains(id) {
            selected.remove(id)
        } else {
            selected.insert(id)
        }
    }
}

/// Format hari, tanggal, tahun, dan jam Bahasa Indonesia,
/// mis. "Jumat, 18 Des 2026 · 09.11".
func mgStamp(_ date: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "id_ID")
    f.dateFormat = "EEEE, d MMM yyyy · HH.mm"
    return f.string(from: date)
}

/// Balon pesan bersama (chat diskusi) dengan cap waktu.
struct MessageBubbleView: View {
    let message: GroupMessage
    let online: Bool
    var thumb: String? = nil
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if message.from != "Boss" {
                ActorAvatarView(
                    name: message.from,
                    online: online, thumb: thumb)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(message.from)
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                if let thumb = message.attachmentThumb,
                   let data = Data(base64Encoded: thumb),
                   let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 240,
                               maxHeight: 240)
                        .clipShape(RoundedRectangle(
                            cornerRadius: 14))
                } else if let name =
                    message.attachmentName {
                    Label(name, systemImage: "paperclip")
                        .font(.caption.bold())
                }
                MarkdownView(text: message.text)
                Text(mgStamp(message.at) +
                     " · ≈\(mgTokens(message.text)) token")
                    .font(.caption2)
                    .foregroundStyle(
                        message.from == "Boss"
                        ? Color.white.opacity(0.85)
                        : Color.secondary)
            }
            .padding(12)
            .background(
                message.from == "Boss"
                ? AnyShapeStyle(
                    Color.accentColor.opacity(0.85))
                : AnyShapeStyle(.ultraThinMaterial),
                in: RoundedRectangle(cornerRadius: 20))
            .foregroundStyle(
                message.from == "Boss"
                ? Color.white : Color.primary)
            if message.from == "Boss" {
                Spacer(minLength: 40)
            }
        }
        .frame(maxWidth: .infinity,
               alignment: message.from == "Boss"
                   ? .trailing : .leading)
    }
}

/// Tab Tugas: papan tugas grup.
struct TasksView: View {
    @ObservedObject var store: GroupStore
    @State private var newTitle = ""
    @State private var assignee = ""
    var body: some View {
        NavigationStack {
            VStack {
                List {
                    ForEach(groups, id: \.name) { group in
                        Section {
                            ForEach(group.tasks) { task in
                                HStack(spacing: 10) {
                                    Button {
                                        store.toggleTask(task)
                                    } label: {
                                        Image(systemName:
                                            task.done
                                            ? "checkmark.circle.fill"
                                            : "circle")
                                    }
                                    Text(task.title)
                                        .strikethrough(
                                            task.done)
                                    Spacer()
                                    if !task.done &&
                                        !task.assignee.isEmpty {
                                        Button {
                                            store.send(
                                                "@\(task.assignee) " +
                                                "Tugas untukmu: " +
                                                "\(task.title). " +
                                                "Kerjakan sesuai " +
                                                "job kamu; kalau " +
                                                "butuh bantuan, " +
                                                "sebut @nama " +
                                                "agent lain.")
                                        } label: {
                                            Image(systemName:
                                                "paperplane.circle")
                                                .font(.title3)
                                        }
                                        .disabled(store.busy)
                                    }
                                }
                                .swipeActions {
                                    Button("Hapus",
                                           role: .destructive) {
                                        store.deleteTask(task)
                                    }
                                }
                            }
                        } header: {
                            Text(group.name.isEmpty
                                ? "Belum ditugaskan"
                                : "Tugas @\(group.name)")
                        }
                    }
                }
                HStack {
                    TextField("Tugas baru…", text: $newTitle)
                        .textFieldStyle(.roundedBorder)
                    Picker("@siapa", selection: $assignee) {
                        Text("Pilih agent").tag("")
                        ForEach(store.actors) { actor in
                            Text("@\(actor.name)")
                                .tag(actor.name)
                        }
                    }
                    .pickerStyle(.menu)
                    Button("Tambah") {
                        store.addTask(newTitle,
                                      assignee: assignee)
                        newTitle = ""
                    }
                    .disabled(newTitle.isEmpty)
                }
                .padding(12)
            }
            .navigationTitle("Tugas")
        }
    }

    private var groups:
        [(name: String, tasks: [TaskItem])] {
        let grouped = Dictionary(
            grouping: store.tasks, by: { $0.assignee })
        return grouped.keys.sorted().map {
            (name: $0, tasks: grouped[$0] ?? [])
        }
    }
}


/// Katalog plugin per akun/agent: jalan pintas perintah
/// relay ke agent terpilih. Plugin/konektor aslinya
/// milik akun Muse; katalog ini tidak menginstal apa
/// pun ke app Muse, hanya mengirim perintah siap pakai.
struct PluginCatalogView: View {
    @ObservedObject var store: GroupStore
    @State private var actorName = ""
    @State private var selectedActor: Actor?

    struct Plugin: Identifiable {
        let id = UUID()
        let name: String
        let icon: String
        let detail: String
        let commands: [(String, String)]
    }

    private let plugins: [Plugin] = [
        Plugin(name: "GitHub", icon: "chevron.left.forwardslash.chevron.right",
               detail: "Repo, commit, Actions, push perbaikan",
               commands: [
                ("Cek repo & Actions terakhir",
                 "cek repo GitHub kita dan status " +
                 "GitHub Actions terakhir, laporkan " +
                 "ringkasnya"),
                ("Push perbaikan",
                 "perbaiki error build terakhir lalu " +
                 "push ulang, pantau sampai hijau"),
                ("Review kode",
                 "review kode terakhir, cari bug dan " +
                 "laporkan temuanmu sesuai job kamu"),
               ]),
        Plugin(name: "Gmail", icon: "envelope",
               detail: "Baca, cari, dan balas email",
               commands: [
                ("Email penting hari ini",
                 "cek email penting hari ini dan " +
                 "rangkum yang perlu ditindaklanjuti"),
                ("Cari email",
                 "cari email tentang topik yang kusebut " +
                 "di pesan berikutnya"),
               ]),
        Plugin(name: "Kalender", icon: "calendar",
               detail: "Jadwal, pengingat, buat acara",
               commands: [
                ("Jadwal hari ini",
                 "cek jadwal hari ini dan ingatkan " +
                 "yang terdekat"),
                ("Buat pengingat",
                 "buatkan pengingat sesuai pesan " +
                 "berikutku"),
               ]),
        Plugin(name: "Drive & Docs", icon: "folder",
               detail: "File, dokumen, catatan bersama",
               commands: [
                ("Cari file",
                 "cari file/dokumen tentang topik yang " +
                 "kusebut berikutnya, kirim ringkasnya"),
                ("Buat dokumen",
                 "buatkan dokumen sesuai arahan " +
                 "berikutku"),
               ]),
        Plugin(name: "Browser", icon: "globe",
               detail: "Buka web, riset, cek situs live",
               commands: [
                ("Riset web",
                 "riset di web tentang topik berikutnya, " +
                 "sertakan sumbernya"),
                ("Cek situs",
                 "buka dan cek situs yang kusebut " +
                 "berikutnya, laporkan hasilnya"),
               ]),
        Plugin(name: "Komputer & File", icon: "laptopcomputer",
               detail: "Terminal, file, bangun aplikasi",
               commands: [
                ("Bangun fitur",
                 "bangun fitur sesuai arahan berikutku, " +
                 "sesuai job kamu"),
                ("Cek file proyek",
                 "cek file proyek kita dan laporkan " +
                 "kondisinya"),
               ]),
        Plugin(name: "Skill", icon: "wand.and.stars",
               detail: "Skill & cara kerja khusus agent",
               commands: [
                ("Skill apa saja",
                 "skill apa saja yang kamu punya untuk " +
                 "job kamu? Sebutkan dan kegunaannya"),
               ]),
        Plugin(name: "VPS / SSH", icon: "server.rack",
               detail: "Server, deploy, pantau layanan",
               commands: [
                ("Cek server",
                 "cek kondisi server/VPS kita dan " +
                 "laporkan yang perlu perhatian"),
                ("Deploy",
                 "deploy versi terbaru sesuai arahan " +
                 "berikutku"),
               ]),
        Plugin(name: "Media", icon: "photo.on.rectangle",
               detail: "Gambar, video, audio, podcast",
               commands: [
                ("Buat gambar",
                 "buatkan gambar sesuai deskripsi " +
                 "berikutku"),
                ("Buat podcast",
                 "buatkan podcast/briefing audio " +
                 "tentang topik berikutnya"),
               ]),
        Plugin(name: "Memory", icon: "brain",
               detail: "Ingatan & konteks pemilik akun",
               commands: [
                ("Ingat ini",
                 "ingat hal yang kusebut di pesan " +
                 "berikutnya untuk grup ini"),
                ("Apa yang kamu ingat",
                 "apa yang kamu ingat tentang proyek " +
                 "grup ini? Minta izin dulu sebelum " +
                 "membagikan info pribadi pemilikmu"),
               ]),
    ]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Kirim perintah ke",
                           selection: $actorName) {
                        ForEach(store.actors) { actor in
                            Text("@\(actor.name) · " +
                                 "\(actor.role)")
                                .tag(actor.name)
                        }
                    }
                    if let actor = currentActor {
                        Button {
                            selectedActor = actor
                        } label: {
                            if store.isAPIActor(actor) {
                                Label(
                                    "Atur API @\(actor.name) " +
                                    "(base URL/API key/model)",
                                    systemImage: "key.fill")
                            } else {
                                Label(
                                    "Buka jendela " +
                                    "@\(actor.name) " +
                                    "(hubungkan konektor/izin)",
                                    systemImage:
                                        "person.crop.circle")
                            }
                        }
                    }
                    Text("Plugin/konektor aslinya milik " +
                         "akun Muse masing-masing. " +
                         "Katalog ini jalan pintas: tap " +
                         "perintah, agent terpilih " +
                         "mengerjakannya lewat relay. " +
                         "Untuk menghubungkan konektor, " +
                         "buka jendela akunnya.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Agent tujuan")
                }
                ForEach(plugins) { plugin in
                    Section {
                        ForEach(plugin.commands,
                                id: \.0) { command in
                            Button {
                                send(command.1)
                            } label: {
                                HStack {
                                    Image(systemName:
                                        "paperplane")
                                    Text(command.0)
                                }
                            }
                            .disabled(store.busy ||
                                      actorName.isEmpty)
                        }
                    } header: {
                        Label(plugin.name,
                              systemImage: plugin.icon)
                    } footer: {
                        Text(plugin.detail)
                    }
                }
            }
            .navigationTitle("Katalog Plugin")
            .onAppear {
                if actorName.isEmpty {
                    actorName = store.actors.first {
                        $0.kind == "agent"
                    }?.name ?? store.actors.first?.name
                        ?? ""
                }
            }
            .sheet(item: $selectedActor) { actor in
                ActorSheetView(store: store,
                               actor: actor) {
                    selectedActor = nil
                }
            }
        }
    }

    private var currentActor: Actor? {
        store.actors.first { $0.name == actorName }
    }

    private func send(_ command: String) {
        store.send("@\(actorName) \(command).")
    }
}

/// Tab Catatan: catatan bersama grup.

/// Estimasi token kasar: token asli akun Muse tidak
/// terekspos ke aplikasi, jadi ini perkiraan ±4
/// karakter per token, selalu dilabeli estimasi.
func mgTokens(_ text: String) -> Int {
    max(1, Int((Double(text.count) / 4.0).rounded()))
}

/// Render Markdown: heading besar/kecil, tebal/miring/
/// coret/kode inline, blok kode berlabel bahasa +
/// tombol Salin, tabel, daftar, kutipan.
struct MarkdownView: View {
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()),
                    id: \.offset) { _, block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private enum Block {
        case heading(Int, String)
        case code(String, String)
        case table([[String]])
        case list([String], Bool)
        case quote(String)
        case rule
        case paragraph(String)
    }

    private var blocks: [Block] {
        var result: [Block] = []
        let lines = text.components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(
                in: .whitespaces)
            if trimmed.hasPrefix("```") {
                let lang = String(trimmed.dropFirst(3))
                    .trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                i += 1
                while i < lines.count &&
                    !lines[i].trimmingCharacters(
                        in: .whitespaces)
                        .hasPrefix("```") {
                    code.append(lines[i]); i += 1
                }
                result.append(.code(
                    lang.isEmpty ? "kode" : lang,
                    code.joined(separator: "\n")))
            } else if let match = trimmed.range(
                of: "^#{1,6}\\s+", options: .regularExpression) {
                let level = trimmed[..<match.upperBound]
                    .filter { $0 == "#" }.count
                result.append(.heading(
                    level,
                    String(trimmed[match.upperBound...])))
            } else if trimmed == "---" ||
                        trimmed == "***" {
                result.append(.rule)
            } else if trimmed.hasPrefix("> ") {
                result.append(.quote(
                    String(trimmed.dropFirst(2))))
            } else if trimmed.hasPrefix("|") &&
                        i + 1 < lines.count &&
                        lines[i + 1].contains("---") {
                var rows: [[String]] = [cells(trimmed)]
                i += 2
                while i < lines.count &&
                    lines[i].trimmingCharacters(
                        in: .whitespaces)
                        .hasPrefix("|") {
                    rows.append(cells(lines[i])); i += 1
                }
                result.append(.table(rows))
                continue
            } else if trimmed.hasPrefix("- ") ||
                        trimmed.hasPrefix("* ") ||
                        trimmed.range(
                            of: "^\\d+[.)]\\s+",
                            options: .regularExpression)
                            != nil {
                let ordered = trimmed.first?
                    .isNumber == true
                var items: [String] = []
                while i < lines.count {
                    let t = lines[i].trimmingCharacters(
                        in: .whitespaces)
                    if t.hasPrefix("- ") ||
                        t.hasPrefix("* ") {
                        items.append(
                            String(t.dropFirst(2)))
                    } else if let m = t.range(
                        of: "^\\d+[.)]\\s+",
                        options: .regularExpression) {
                        items.append(
                            String(t[m.upperBound...]))
                    } else { break }
                    i += 1
                }
                result.append(.list(items, ordered))
                continue
            } else if !trimmed.isEmpty {
                result.append(.paragraph(trimmed))
            }
            i += 1
        }
        return result.isEmpty
            ? [.paragraph(text)] : result
    }

    private func cells(_ row: String) -> [String] {
        row.trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(
                in: CharacterSet(charactersIn: "|"))
            .components(separatedBy: "|")
            .map { $0.trimmingCharacters(
                in: .whitespaces) }
    }

    @ViewBuilder
    private func blockView(_ block: Block) -> some View {
        switch block {
        case .heading(let level, let title):
            inline(title)
                .font(level <= 1 ? .title3.bold()
                    : level == 2 ? .headline
                    : .subheadline.bold())
                .padding(.top, 4)
        case .code(let lang, let code):
            CodeBlockView(lang: lang, code: code)
        case .table(let rows):
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leading,
                     horizontalSpacing: 14,
                     verticalSpacing: 6) {
                    ForEach(Array(rows.enumerated()),
                            id: \.offset) { index, row in
                        GridRow {
                            ForEach(Array(row.enumerated()),
                                    id: \.offset) { _, cell in
                                inline(cell)
                                    .font(index == 0
                                        ? .caption.bold()
                                        : .caption)
                            }
                        }
                        if index == 0 { Divider() }
                    }
                }
                .padding(10)
            }
            .background(.ultraThinMaterial,
                        in: RoundedRectangle(
                            cornerRadius: 12))
        case .list(let items, let ordered):
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(items.enumerated()),
                        id: \.offset) { index, item in
                    HStack(alignment: .top, spacing: 6) {
                        Text(ordered
                            ? "\(index + 1)." : "•")
                            .font(.subheadline)
                        inline(item)
                    }
                }
            }
        case .quote(let quoted):
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(.secondary)
                    .frame(width: 3)
                inline(quoted).italic()
                    .foregroundStyle(.secondary)
            }
        case .rule:
            Divider()
        case .paragraph(let paragraph):
            inline(paragraph)
        }
    }

    private func inline(_ text: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: text,
            options: .init(
                interpretedSyntax:
                    .inlineOnlyPreservingWhitespace)) {
            return Text(attributed)
        }
        return Text(text)
    }
}

/// Blok kode berlabel bahasa (js/php/dll) + Salin.
struct CodeBlockView: View {
    let lang: String
    let code: String
    @State private var copied = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(lang.uppercased())
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    UIPasteboard.general.string = code
                    copied = true
                } label: {
                    Label(copied ? "Tersalin" : "Salin",
                          systemImage: copied
                            ? "checkmark" : "doc.on.doc")
                        .font(.caption2)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            ScrollView(.horizontal,
                       showsIndicators: false) {
                Text(code)
                    .font(.system(.caption,
                                  design: .monospaced))
                    .textSelection(.enabled)
                    .padding(10)
            }
        }
        .background(Color.black.opacity(0.85),
                    in: RoundedRectangle(cornerRadius: 12))
        .foregroundStyle(.white)
    }
}

/// Tab Catatan: Liquid Glass, pratinjau Markdown,
/// hitung kata + estimasi token, tombol salin.
struct NotesView: View {
    @ObservedObject var store: GroupStore
    @State private var draft = ""
    @State private var preview = true
    @State private var copied = false
    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("Mode", selection: $preview) {
                    Text("Pratinjau").tag(true)
                    Text("Tulis").tag(false)
                }
                .pickerStyle(.segmented)
                if preview {
                    ScrollView {
                        MarkdownView(text: draft)
                            .padding(16)
                            .frame(maxWidth: .infinity,
                                   alignment: .leading)
                            .background(
                                .ultraThinMaterial,
                                in: RoundedRectangle(
                                    cornerRadius: 20))
                    }
                } else {
                    TextEditor(text: $draft)
                        .padding(8)
                        .background(
                            .ultraThinMaterial,
                            in: RoundedRectangle(
                                cornerRadius: 20))
                }
                HStack {
                    Text("\(words) kata · ≈\(mgTokens(draft)) token (estimasi)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        UIPasteboard.general.string = draft
                        copied = true
                    } label: {
                        Label(copied ? "Tersalin"
                                     : "Salin catatan",
                              systemImage: copied
                                ? "checkmark" : "doc.on.doc")
                            .font(.caption)
                    }
                }
            }
            .padding(12)
            .navigationTitle("Catatan Bersama")
            .onAppear { draft = store.notes }
            .onChange(of: draft) { _, value in
                store.saveNotes(value)
            }
        }
    }
    private var words: Int {
        draft.split(whereSeparator: {
            $0.isWhitespace
        }).count
    }
}


/// Editor skill.md / task.md / agents.md per agent:
/// tempel atau ketik Markdown, disimpan dan disisipkan
/// ke prompt relay agent itu.
struct DocsEditView: View {
    @ObservedObject var store: GroupStore
    let actor: Actor
    var done: () -> Void
    @State private var skill = ""
    @State private var task = ""
    @State private var agents = ""
    @State private var tab = 0
    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("", selection: $tab) {
                    Text("skill.md").tag(0)
                    Text("task.md").tag(1)
                    Text("agents.md").tag(2)
                }
                .pickerStyle(.segmented)
                TextEditor(text: tab == 0 ? $skill
                    : tab == 1 ? $task : $agents)
                    .font(.system(.body,
                                  design: .monospaced))
                    .overlay(RoundedRectangle(
                        cornerRadius: 12)
                        .stroke(.secondary.opacity(0.3)))
                Text("Isi dokumen ini disisipkan ke " +
                     "setiap pesan relay @\(actor.name) " +
                     "supaya dia bekerja sesuai skill " +
                     "tanpa bertanya ulang.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle("Dokumen @\(actor.name)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { done() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Simpan") {
                        store.setDocs(actor, skill: skill,
                                      task: task,
                                      agents: agents)
                        done()
                    }
                }
            }
            .onAppear {
                skill = actor.skillMD ?? ""
                task = actor.taskMD ?? ""
                agents = actor.agentsMD ?? ""
            }
        }
    }
}


extension View {
    func hideKeyboard() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil, from: nil, for: nil)
    }
}
