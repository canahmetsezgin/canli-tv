import LocalAuthentication
import SwiftUI

struct PinKutusu: View {
    let baslik: String
    @Binding var pin: String
    var body: some View {
        SecureField(baslik, text: $pin)
            .keyboardType(.numberPad).multilineTextAlignment(.center).font(.title2.monospacedDigit())
            .padding(.horizontal, 12).frame(height: 54)
            .background(Renk.yuksek, in: RoundedRectangle(cornerRadius: 6))
            .foregroundStyle(Renk.yazi)
            .onChange(of: pin) { p in
                let t = String(p.filter(\.isNumber).prefix(4))
                if t != p { pin = t }
            }
    }
}

struct CocukModuSayfasi: View {
    @EnvironmentObject private var depo: Depo
    @EnvironmentObject private var oynatici: Oynatici
    @State private var pin = ""
    @State private var izin: Set<String> = []
    @State private var arama = ""

    private static let ipuclari = ["cocuk", "kids", "cizgi", "animasyon", "animation", "bebek", "cartoon", "junior"]

    static func onerilen(_ gruplar: [GrupBilgi]) -> Set<String> {
        Set(gruplar.filter { g in ipuclari.contains { Metin.sade(g.ad).contains($0) } }.map(\.id))
    }

    var body: some View {
        let aranan = Metin.sade(arama)
        List {
            Section {
                PinKutusu(baslik: "4 haneli PIN", pin: $pin).listRowInsets(EdgeInsets())
                Button("Çocuk modunu başlat") {
                    oynatici.kapat()
                    var a = depo.ayar
                    a.cocukPin = pin
                    a.cocukIzin = izin
                    a.cocukAcik = true
                    depo.ayar = a
                }
                .disabled(pin.count != 4 || izin.isEmpty)
            } footer: {
                Text("Yalnızca aşağıda seçtiğin \(izin.count) kategori görünür. Çıkmak için PIN gerekir.")
            }
            .listRowBackground(Renk.panel)
            ForEach(depo.kaynaklar) { k in
                let gruplar = (depo.icerikler[k.id]?.gruplar ?? [])
                    .filter { aranan.isEmpty || Metin.sade($0.ad).contains(aranan) }
                if !gruplar.isEmpty {
                    Section(k.ad) {
                        ForEach(gruplar) { g in
                            Toggle(isOn: Binding(get: { izin.contains(g.id) },
                                                 set: { if $0 { izin.insert(g.id) } else { izin.remove(g.id) } })) {
                                Text(g.ad) + Text("  \(g.tur.rawValue)").foregroundColor(Renk.soluk)
                            }
                        }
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
        .navigationTitle("Çocuk modu")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard izin.isEmpty else { return }
            izin = depo.ayar.cocukIzin
            if izin.isEmpty { izin = Self.onerilen(depo.kaynaklar.flatMap { depo.icerikler[$0.id]?.gruplar ?? [] }) }
        }
    }
}

/// Çocuk modu açıkken Listelerim sekmesinin yerine gelir.
struct CocukKilidi: View {
    @EnvironmentObject private var depo: Depo
    @State private var pin = ""
    @State private var yanlis = false

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.fill").font(.largeTitle).foregroundStyle(Renk.sari)
            Text("Çocuk modu açık").font(.title2.bold()).foregroundStyle(Renk.yazi)
            PinKutusu(baslik: "PIN", pin: $pin).frame(width: 180)
            if yanlis { Text("PIN yanlış").foregroundStyle(Renk.kirmizi) }
            Button("PIN'i unuttum") {
                LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Çocuk modundan çıkmak için") { tamam, _ in
                    if tamam { Task { @MainActor in depo.ayar.cocukAcik = false } }
                }
            }
            .foregroundStyle(Renk.soluk).frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Renk.zemin)
        .onChange(of: pin) { p in
            guard p.count == 4 else { if !p.isEmpty { yanlis = false }; return }
            if p == depo.ayar.cocukPin { depo.ayar.cocukAcik = false } else { yanlis = true; pin = "" }
        }
    }
}
