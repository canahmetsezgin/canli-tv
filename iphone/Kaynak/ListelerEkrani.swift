import SwiftUI
import UniformTypeIdentifiers

struct ListelerEkrani: View {
    @EnvironmentObject private var depo: Depo
    @State private var ekleAcik = false
    @State private var silinecek: Kaynak?

    var body: some View {
        NavigationStack {
            Group {
                if depo.kaynaklar.isEmpty {
                    VStack(spacing: 0) {
                        Bos(baslik: "Liste eklenmedi", aciklama: "Bilgilerin yalnızca bu telefonda saklanır.")
                        Button("Liste ekle") { ekleAcik = true }.buttonStyle(Dugme(ana: true))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(depo.kaynaklar) { k in satir(k).listRowBackground(Renk.panel) }
                        .scrollContentBackground(.hidden)
                }
            }
            .background(Renk.zemin)
            .navigationTitle("Listelerim")
            .toolbar {
                Button { ekleAcik = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Liste ekle")
            }
            .sheet(isPresented: $ekleAcik) { ListeEkle().environmentObject(depo) }
            .alert("Liste yenilenemedi", isPresented: Binding(
                get: { depo.hata != nil && !ekleAcik }, set: { if !$0 { depo.hata = nil } }
            )) { Button("Tamam") {} } message: { Text(depo.hata ?? "") }
            .confirmationDialog("Bu liste ve Benim TV'mdeki kanalları silinsin mi?", isPresented: Binding(
                get: { silinecek != nil }, set: { if !$0 { silinecek = nil } }
            ), titleVisibility: .visible, presenting: silinecek) { k in
                Button("Listeyi sil", role: .destructive) { depo.sil(k) }
                Button("Vazgeç", role: .cancel) {}
            }
        }
    }

    private func satir(_ k: Kaynak) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(k.ad)
                Text(depo.sayilar(k)).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            if depo.yuklenen == k.id {
                ProgressView()
            } else if k.tur != .dosya {
                Button { Task { _ = await depo.ekle(k) } } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                }
                .buttonStyle(.plain).accessibilityLabel("Listeyi yenile")
            }
        }
        .swipeActions {
            Button("Sil") { silinecek = k }.tint(.red)
        }
    }
}

struct ListeEkle: View {
    @EnvironmentObject private var depo: Depo
    @Environment(\.dismiss) private var kapat
    @State private var tur = KaynakTuru.link
    @State private var ad = ""
    @State private var adres = ""
    @State private var kullanici = ""
    @State private var sifre = ""
    @State private var dosya: Data?
    @State private var dosyaAdi = ""
    @State private var seciciAcik = false

    private var yukleniyor: Bool { depo.yuklenen != nil }

    private var hazir: Bool {
        switch tur {
        case .link: return adres.contains("://")
        case .dosya: return dosya != nil
        case .xtream: return !adres.isEmpty && !kullanici.isEmpty && !sifre.isEmpty
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Tür", selection: $tur) {
                    Text("Link").tag(KaynakTuru.link)
                    Text("Dosya").tag(KaynakTuru.dosya)
                    Text("Xtream").tag(KaynakTuru.xtream)
                }
                .pickerStyle(.segmented)

                Section {
                    TextField("Liste adı (isteğe bağlı)", text: $ad)
                    switch tur {
                    case .link:
                        TextField("M3U linki", text: $adres).keyboardType(.URL)
                    case .dosya:
                        Button(dosya == nil ? "M3U dosyası seç" : dosyaAdi) { seciciAcik = true }
                    case .xtream:
                        TextField("Sunucu (ornek.com:8080)", text: $adres).keyboardType(.URL)
                        TextField("Kullanıcı adı", text: $kullanici)
                        SecureField("Şifre", text: $sifre)
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                if let hata = depo.hata {
                    Section { Text(hata).foregroundStyle(.red) }
                }
            }
            .disabled(yukleniyor)
            .navigationTitle("Liste ekle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { kapat() } }
                ToolbarItem(placement: .confirmationAction) {
                    if yukleniyor { ProgressView() } else {
                        Button("Ekle") { Task { await ekle() } }.disabled(!hazir)
                    }
                }
            }
            .interactiveDismissDisabled(yukleniyor)
            .fileImporter(isPresented: $seciciAcik, allowedContentTypes: [.m3uPlaylist, .plainText, .data]) { s in
                dosyaOku(s)
            }
            .onAppear { depo.hata = nil }
            .onDisappear { depo.hata = nil }
        }
    }

    private func dosyaOku(_ sonuc: Result<URL, Error>) {
        guard case .success(let url) = sonuc else { return }
        let izin = url.startAccessingSecurityScopedResource()
        defer { if izin { url.stopAccessingSecurityScopedResource() } }
        if let v = try? Data(contentsOf: url) {
            dosya = v
            dosyaAdi = url.lastPathComponent
            depo.hata = nil
        } else {
            depo.hata = "Dosya okunamadı."
        }
    }

    private func ekle() async {
        depo.hata = nil
        let temiz = adres.trimmingCharacters(in: .whitespacesAndNewlines)
        var isim = ad.trimmingCharacters(in: .whitespaces)
        if isim.isEmpty { isim = tur == .dosya ? dosyaAdi : (URL(string: Yukleyici.sunucu(temiz))?.host ?? "Listem") }
        let k = Kaynak(ad: isim, tur: tur, adres: tur == .dosya ? "" : temiz,
                       kullanici: tur == .xtream ? kullanici.trimmingCharacters(in: .whitespaces) : "",
                       sifre: tur == .xtream ? sifre : "")
        if await depo.ekle(k, dosya: tur == .dosya ? dosya : nil) { kapat() }
    }
}
