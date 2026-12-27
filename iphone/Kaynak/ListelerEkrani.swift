import SwiftUI
import UniformTypeIdentifiers

struct ListelerEkrani: View {
    @EnvironmentObject private var depo: Depo
    /// Seçilen bölümün sekmesine geçer.
    let gec: (Sekme) -> Void
    @State private var ekleAcik = false
    @State private var yol = NavigationPath()

    var body: some View {
        NavigationStack(path: $yol) {
            List {
                Section {
                    ForEach(depo.kaynaklar) { k in NavigationLink(value: k.id) { satir(k) } }
                    Button { ekleAcik = true } label: {
                        Label("Liste ekle", systemImage: "plus").fontWeight(.semibold).foregroundStyle(Renk.sari)
                    }
                } footer: {
                    Text(depo.kaynaklar.isEmpty
                         ? "Bilgilerin yalnızca bu telefonda saklanır."
                         : "Bir listeye dokun, yalnızca onun kanallarına, filmlerine ve dizilerine gir.")
                }
                .listRowBackground(Renk.panel)
                AyarBolumleri()
            }
            .scrollContentBackground(.hidden)
            .background(Renk.zemin)
            .navigationTitle("Listelerim")
            .navigationDestination(for: String.self) { id in
                if let k = depo.kaynak(id) {
                    ListeSayfasi(kaynak: k, gec: gec) { yol = NavigationPath() }
                }
            }
            .sheet(isPresented: $ekleAcik) { ListeEkle() }
        }
    }

    private func satir(_ k: Kaynak) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(k.ad).fontWeight(.semibold).foregroundStyle(Renk.yazi)
                Text(depo.sayilar(k)).font(.subheadline).foregroundStyle(Renk.soluk)
            }
            Spacer()
            if depo.yuklenen == k.id { ProgressView() }
            else if let g = k.kalanGun, g <= 7 { Text(g < 0 ? "Süresi doldu" : "\(g) gün kaldı").font(.subheadline).foregroundStyle(Renk.kirmizi) }
            else if depo.seciliListe == k.id { Text("Açık").font(.subheadline).foregroundStyle(Renk.sari) }
        }
    }
}

/// Listelerin altındaki ayarlar.
struct AyarBolumleri: View {
    @EnvironmentObject private var depo: Depo
    @EnvironmentObject private var indirici: Indirici

    var body: some View {
        Section {
            NavigationLink { IndirilenlerEkrani() } label: {
                HStack {
                    Label("İndirilenler", systemImage: "arrow.down.circle")
                    Spacer()
                    if !indirici.liste.isEmpty { Text("\(indirici.liste.count)").foregroundStyle(Renk.soluk) }
                }
            }
            NavigationLink { KayitlarEkrani() } label: { Label("Kayıtlar", systemImage: "record.circle") }
            NavigationLink { CocukModuSayfasi() } label: { Label("Çocuk modu", systemImage: "lock") }
                .disabled(depo.kaynaklar.isEmpty)
        }
        .foregroundStyle(Renk.yazi)
        .listRowBackground(Renk.panel)
        Section("Oynatma") {
            Toggle("Arka planda ses sürsün", isOn: $depo.ayar.arkaPlanSes)
            Toggle("Kanal açılmazsa yedeğini dene", isOn: $depo.ayar.yedekYayin)
        }
        .foregroundStyle(Renk.yazi)
        .listRowBackground(Renk.panel)
        YedekBolumu()
    }
}

/// Tek bir listenin içi: bölümleri, kategorileri ve ayarları.
struct ListeSayfasi: View {
    @EnvironmentObject private var depo: Depo
    let kaynak: Kaynak
    let gec: (Sekme) -> Void
    let geri: () -> Void
    @State private var ad = ""
    @EnvironmentObject private var epg: Epg
    @State private var akis = ""
    @State private var silAcik = false

    var body: some View {
        let i = depo.icerikler[kaynak.id] ?? Icerikler()
        List {
            Section {
                bolum("Canlı TV", i.tumCanli.count, "kanal", .canli)
                bolum("Filmler", i.tumFilmler.count, "film", .film)
                bolum("Diziler", i.tumDiziler.count, "dizi", .dizi)
            }
            .listRowBackground(Renk.panel)
            Section {
                NavigationLink {
                    KategoriGizle(kaynak: kaynak)
                } label: {
                    HStack {
                        Text("Kategorileri gizle")
                        Spacer()
                        let n = i.gruplar.filter { depo.ayar.gizli.contains($0.id) }.count
                        if n > 0 { Text("\(n) gizli").foregroundStyle(Renk.soluk) }
                    }
                }
                NavigationLink("Çalışmayan kanalları bul") { TaramaSayfasi(kaynak: kaynak) }
                HStack {
                    Text("Ad")
                    TextField("Liste adı", text: $ad).multilineTextAlignment(.trailing).foregroundStyle(Renk.soluk)
                        .submitLabel(.done).onSubmit(adKaydet)
                }
                if kaynak.tur != .dosya {
                    Button { Task { _ = await depo.ekle(kaynak) } } label: {
                        HStack {
                            Text("Listeyi yenile")
                            Spacer()
                            if depo.yuklenen == kaynak.id { ProgressView() }
                        }
                    }
                    .disabled(depo.yuklenen != nil)
                }
            }
            .listRowBackground(Renk.panel)
            if let b = kaynak.bitis {
                Section("Abonelik") {
                    HStack {
                        Text("Bitiş")
                        Spacer()
                        Text(b.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "tr_TR"))))
                            .foregroundStyle((kaynak.kalanGun ?? 99) <= 7 ? Renk.kirmizi : Renk.soluk)
                    }
                    if let n = kaynak.enFazlaBaglanti {
                        HStack { Text("Aynı anda izleme"); Spacer(); Text("\(n) cihaz").foregroundStyle(Renk.soluk) }
                    }
                }
                .listRowBackground(Renk.panel)
            }
            Section {
                TextField("Ayrı XMLTV adresi (isteğe bağlı)", text: $akis)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.done).onSubmit(akisKaydet)
                Button {
                    akisKaydet()
                    Task {
                        guard let k = depo.kaynak(kaynak.id) else { return }
                        await epg.yukle(k, kanallar: depo.canliKanallar(k.id), zorla: true)
                    }
                } label: {
                    HStack {
                        Text("Yayın akışını yenile")
                        Spacer()
                        if epg.yuklenen == kaynak.id { ProgressView() }
                        else { Text("\(epg.programSayisi(kaynak.id)) kanal").foregroundStyle(Renk.soluk) }
                    }
                }
                .disabled(epg.yuklenen != nil)
            } header: { Text("Yayın akışı") }
            .listRowBackground(Renk.panel)
            Section {
                Button("Listeyi sil", role: .destructive) { silAcik = true }
            }
            .listRowBackground(Renk.panel)
        }
        .foregroundStyle(Renk.yazi)
        .scrollContentBackground(.hidden)
        .background(Renk.zemin)
        .navigationTitle(kaynak.ad)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { ad = kaynak.ad; akis = kaynak.epgAdresi ?? "" }
        .onDisappear { adKaydet(); akisKaydet() }
        .alert("Liste yenilenemedi", isPresented: Binding(get: { depo.hata != nil }, set: { if !$0 { depo.hata = nil } })) {
            Button("Tamam") {}
        } message: { Text(depo.hata ?? "") }
        .confirmationDialog("Bu liste ve Benim TV'mdeki kanalları silinsin mi?", isPresented: $silAcik,
                            titleVisibility: .visible) {
            Button("Listeyi sil", role: .destructive) { geri(); depo.sil(kaynak) }
            Button("Vazgeç", role: .cancel) {}
        }
    }

    private func bolum(_ baslik: String, _ sayi: Int, _ birim: String, _ s: Sekme) -> some View {
        Button {
            depo.seciliListe = kaynak.id
            gec(s)
        } label: {
            HStack(spacing: 14) {
                Capsule().fill(s.renk).frame(width: 34, height: 11)
                Text(baslik).font(.title3.bold())
                Spacer()
                Text(sayi == 0 ? "Yok" : "\(sayi) \(birim)").foregroundStyle(Renk.soluk)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Renk.soluk)
            }
            .frame(minHeight: 46).contentShape(Rectangle())
        }
        .disabled(sayi == 0)
        .opacity(sayi == 0 ? 0.5 : 1)
    }

    private func akisKaydet() {
        let yeni = akis.trimmingCharacters(in: .whitespaces)
        guard var k = depo.kaynak(kaynak.id), (k.epgAdresi ?? "") != yeni else { return }
        k.epgAdresi = yeni.isEmpty ? nil : yeni
        depo.degistir(k)
    }

    private func adKaydet() {
        let yeni = ad.trimmingCharacters(in: .whitespaces)
        guard !yeni.isEmpty, var k = depo.kaynak(kaynak.id), k.ad != yeni else { return }
        k.ad = yeni
        depo.degistir(k)
    }
}

struct KategoriGizle: View {
    @EnvironmentObject private var depo: Depo
    let kaynak: Kaynak
    @State private var arama = ""
    @State private var gizli: Set<String> = []

    var body: some View {
        let gruplar = depo.icerikler[kaynak.id]?.gruplar ?? []
        let aranan = Metin.sade(arama)
        List {
            ForEach(Icerikler.Tur.allCases, id: \.self) { t in
                let bunlar = gruplar.filter { $0.tur == t && (aranan.isEmpty || Metin.sade($0.ad).contains(aranan)) }
                if !bunlar.isEmpty {
                    Section {
                        ForEach(bunlar) { g in
                            Toggle(isOn: Binding(get: { !gizli.contains(g.id) },
                                                 set: { if $0 { gizli.remove(g.id) } else { gizli.insert(g.id) } })) {
                                Text(g.ad) + Text("  \(g.sayi)").foregroundColor(Renk.soluk)
                            }
                        }
                    } header: {
                        HStack {
                            Text(t.rawValue)
                            Spacer()
                            Button("Hepsini gizle") { gizli.formUnion(bunlar.map(\.id)) }
                            Button("Hepsini göster") { gizli.subtract(bunlar.map(\.id)) }.padding(.leading, 12)
                        }
                        .font(.subheadline)
                    }
                    .textCase(nil)
                    .listRowBackground(Renk.panel)
                }
            }
        }
        .foregroundStyle(Renk.yazi)
        .scrollContentBackground(.hidden)
        .background(Renk.zemin)
        .searchable(text: $arama, prompt: "Kategori ara")
        .navigationTitle("Gösterilen kategoriler")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { gizli = depo.ayar.gizli }
        // Her dokunuşta bütün listeyi yeniden hazırlamamak için çıkışta kaydedilir.
        .onDisappear { depo.ayar.gizli = gizli }
    }
}

// MARK: Yedekleme

struct YedekDosyasi: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let veri: Data
    init(veri: Data) { self.veri = veri }
    init(configuration: ReadConfiguration) throws { veri = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: veri) }
}

struct YedekBolumu: View {
    @EnvironmentObject private var depo: Depo
    @State private var dosya: YedekDosyasi?
    @State private var kaydetAcik = false
    @State private var yukleAcik = false
    @State private var bekleyen: Data?
    @State private var sonuc: String?

    var body: some View {
        Section {
            Button("Yedek al") {
                dosya = depo.yedekVerisi().map(YedekDosyasi.init)
                kaydetAcik = dosya != nil
            }
            .disabled(depo.kaynaklar.isEmpty)
            .fileExporter(isPresented: $kaydetAcik, document: dosya, contentType: .json,
                          defaultFilename: "CanliTV-yedek") { if case .success = $0 { sonuc = "Yedek kaydedildi." } }
            Button("Yedekten geri yükle") { yukleAcik = true }
                .fileImporter(isPresented: $yukleAcik, allowedContentTypes: [.json]) { s in
                    guard case .success(let u) = s else { return }
                    let izin = u.startAccessingSecurityScopedResource()
                    defer { if izin { u.stopAccessingSecurityScopedResource() } }
                    bekleyen = try? Data(contentsOf: u)
                }
                .confirmationDialog("Telefondaki listeler ve Benim TV'm yedektekilerle değiştirilsin mi?",
                                    isPresented: Binding(get: { bekleyen != nil }, set: { if !$0 { bekleyen = nil } }),
                                    titleVisibility: .visible, presenting: bekleyen) { v in
                    Button("Geri yükle", role: .destructive) {
                        Task {
                            let tamam = await depo.yedektenAl(v)
                            sonuc = tamam ? "Yedek geri yüklendi." : depo.hata ?? "Bazı listeler indirilemedi."
                            depo.hata = nil
                        }
                    }
                    Button("Vazgeç", role: .cancel) {}
                }
        } header: { Text("Yedekleme") } footer: {
            Text("Yedek dosyasında liste adreslerin ve şifrelerin bulunur. Kimseyle paylaşma.")
        }
        .foregroundStyle(Renk.yazi)
        .listRowBackground(Renk.panel)
        .alert(sonuc ?? "", isPresented: Binding(get: { sonuc != nil }, set: { if !$0 { sonuc = nil } })) {
            Button("Tamam") {}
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
