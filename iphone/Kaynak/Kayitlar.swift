import SwiftUI

struct Kayit: Identifiable {
    var id: URL { yol }
    let yol: URL
    let tarih: Date
    let boyut: Int64
    var ad: String { yol.deletingPathExtension().lastPathComponent }

    static func hepsi() -> [Kayit] {
        let a: Set<URLResourceKey> = [.creationDateKey, .fileSizeKey]
        return ((try? FileManager.default.contentsOfDirectory(at: Disk.kayitlar, includingPropertiesForKeys: Array(a))) ?? [])
            .compactMap { u in
                guard let d = try? u.resourceValues(forKeys: a), let boy = d.fileSize, boy > 0 else { return nil }
                return Kayit(yol: u, tarih: d.creationDate ?? .distantPast, boyut: Int64(boy))
            }
            .sorted { $0.tarih > $1.tarih }
    }

    /// VLC'nin verdiği karışık dosya adını "Kanal 27.12.2026 22.40" biçimine çevirir.
    static func adlandir(_ yol: String, kanal: String, tarih: Date) {
        let eski = URL(fileURLWithPath: yol)
        let b = DateFormatter()
        b.dateFormat = "dd.MM.yyyy HH.mm.ss"
        let ad = kanal.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined(separator: " ")
        let yeni = Disk.kayitlar.appendingPathComponent("\(ad) \(b.string(from: tarih))")
            .appendingPathExtension(eski.pathExtension.isEmpty ? "ts" : eski.pathExtension)
        try? FileManager.default.moveItem(at: eski, to: yeni)
    }
}

struct KayitlarEkrani: View {
    @EnvironmentObject private var oynatici: Oynatici
    @State private var kayitlar: [Kayit] = []

    var body: some View {
        List {
            if kayitlar.isEmpty {
                Bos(baslik: "Kayıt yok", aciklama: "Canlı yayında üç nokta menüsünden kaydı başlat. Kayıt sürerken uygulama açık kalmalı.")
                    .frame(maxWidth: .infinity).listRowBackground(Renk.zemin)
            }
            ForEach(kayitlar) { k in
                HStack {
                    Button {
                        let kanal = Kanal(kaynak: "kayit", ad: k.ad, grup: "", logo: nil, adres: k.yol.absoluteString)
                        oynatici.filmAc(.init(kanal: kanal, baslik: k.ad, film: true, arsiv: true))
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(k.ad).fontWeight(.semibold).foregroundStyle(Renk.yazi)
                            Text(ByteCountFormatter.string(fromByteCount: k.boyut, countStyle: .file))
                                .font(.subheadline).foregroundStyle(Renk.soluk)
                        }
                        .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    ShareLink(item: k.yol) { Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44) }
                        .buttonStyle(.borderless).accessibilityLabel("Paylaş")
                }
                .swipeActions {
                    Button("Sil", role: .destructive) {
                        try? FileManager.default.removeItem(at: k.yol)
                        kayitlar = Kayit.hepsi()
                    }
                }
                .listRowBackground(Renk.panel)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Renk.zemin)
        .navigationTitle("Kayıtlar")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { kayitlar = Kayit.hepsi() }
    }
}
