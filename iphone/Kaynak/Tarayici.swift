import SwiftUI

/// Kanalları tek tek yoklar. Abonelikler çoğunlukla tek bağlantıya izin verdiği için sırayla gider.
@MainActor
final class Tarayici: ObservableObject {
    @Published private(set) var calisiyor = false
    @Published private(set) var biten = 0
    @Published private(set) var toplam = 0
    @Published private(set) var acilmayan = 0
    private var is_: Task<Void, Never>?

    func basla(_ kanallar: [Kanal], depo: Depo) {
        guard !calisiyor else { return }
        calisiyor = true
        biten = 0; acilmayan = 0; toplam = kanallar.count
        is_ = Task {
            for k in kanallar {
                if Task.isCancelled { break }
                let acik = await Yukleyici.yayinAcikMi(k)
                if Task.isCancelled { break }
                depo.durumKaydet(k, acik: acik)
                biten += 1
                if !acik { acilmayan += 1 }
            }
            depo.kapaliKaydet()
            calisiyor = false
        }
    }

    func dur() { is_?.cancel() }
}

struct TaramaSayfasi: View {
    @EnvironmentObject private var depo: Depo
    @EnvironmentObject private var oynatici: Oynatici
    @StateObject private var tarayici = Tarayici()
    let kaynak: Kaynak

    var body: some View {
        let i = depo.icerikler[kaynak.id] ?? Icerikler()
        List {
            Section {
                if tarayici.calisiyor {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("\(tarayici.biten) / \(tarayici.toplam) kanal denendi, \(tarayici.acilmayan) açılmadı")
                        IlerlemeCubugu(oran: Double(tarayici.biten) / Double(max(tarayici.toplam, 1)), renk: Renk.sari)
                        Button("Durdur") { tarayici.dur() }.buttonStyle(Dugme())
                    }
                    .padding(.vertical, 6)
                } else if tarayici.toplam > 0 {
                    Text(tarayici.acilmayan == 0 ? "Denenen \(tarayici.biten) kanalın hepsi açıldı."
                         : "\(tarayici.biten) kanaldan \(tarayici.acilmayan) tanesi açılmadı.")
                }
                Toggle("Açılmayan kanalları gizle", isOn: $depo.ayar.kapaliGizle)
            } footer: {
                Text("Kanallar sırayla denenir, büyük kategorilerde uzun sürer. Tarama sırasında açık yayın kapatılır.")
            }
            .listRowBackground(Renk.panel)
            Section("Taranacak kategori") {
                ForEach(i.canli) { g in
                    Button {
                        oynatici.kapat()
                        tarayici.basla(g.ogeler, depo: depo)
                    } label: {
                        HStack {
                            Text(g.ad)
                            Spacer()
                            Text("\(g.ogeler.count)").foregroundStyle(Renk.soluk)
                        }
                    }
                    .disabled(tarayici.calisiyor)
                }
            }
            .listRowBackground(Renk.panel)
        }
        .foregroundStyle(Renk.yazi)
        .scrollContentBackground(.hidden)
        .background(Renk.zemin)
        .navigationTitle("Çalışmayan kanalları bul")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { tarayici.dur() }
    }
}
