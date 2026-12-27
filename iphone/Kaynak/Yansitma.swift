import MobileVLCKit
import SwiftUI

/// Ağdaki Chromecast uyumlu televizyonları arar.
final class Yansitici: NSObject, ObservableObject, VLCRendererDiscovererDelegate {
    @Published private(set) var cihazlar: [VLCRendererItem] = []
    private var arayicilar: [VLCRendererDiscoverer] = []

    func ara() {
        guard arayicilar.isEmpty else { return }
        arayicilar = (VLCRendererDiscoverer.list() ?? []).compactMap { VLCRendererDiscoverer(name: $0.name) }
        for a in arayicilar {
            a.delegate = self
            _ = a.start()
        }
    }

    func dur() {
        arayicilar.forEach { $0.stop() }
        arayicilar = []
    }

    func rendererDiscovererItemAdded(_ rendererDiscoverer: VLCRendererDiscoverer, item: VLCRendererItem) {
        DispatchQueue.main.async {
            if !self.cihazlar.contains(where: { $0.name == item.name }) { self.cihazlar.append(item) }
        }
    }

    func rendererDiscovererItemDeleted(_ rendererDiscoverer: VLCRendererDiscoverer, item: VLCRendererItem) {
        DispatchQueue.main.async { self.cihazlar.removeAll { $0 === item } }
    }
}

struct TelevizyonaGonder: View {
    @EnvironmentObject private var oynatici: Oynatici
    @Environment(\.dismiss) private var kapat
    @StateObject private var yansitici = Yansitici()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    satir("Bu iPhone", secili: oynatici.televizyon == nil) { oynatici.gonder(nil) }
                    ForEach(yansitici.cihazlar, id: \.name) { c in
                        satir(c.name, secili: oynatici.televizyon == c.name) { oynatici.gonder(c) }
                    }
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Televizyon aranıyor").foregroundStyle(Renk.soluk)
                    }
                } footer: {
                    Text("Televizyonun ya da kutun Chromecast desteklemeli ve telefonla aynı Wi-Fi'da olmalı. Yerel ağ izni istenirse izin ver.")
                }
                .listRowBackground(Renk.panel)
            }
            .scrollContentBackground(.hidden)
            .background(Renk.zemin)
            .navigationTitle("Televizyona gönder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Bitti") { kapat() } }
        }
        .presentationDetents([.medium, .large])
        .onAppear { yansitici.ara() }
        .onDisappear { yansitici.dur() }
    }

    private func satir(_ ad: String, secili: Bool, _ islem: @escaping () -> Void) -> some View {
        Button { islem(); kapat() } label: {
            HStack {
                Text(ad).foregroundStyle(Renk.yazi)
                Spacer()
                if secili { Image(systemName: "checkmark").foregroundStyle(Renk.sari) }
            }
        }
    }
}
