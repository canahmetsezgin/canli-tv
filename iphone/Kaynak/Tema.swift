import SwiftUI

enum Renk {
    static let zemin = Color(hex: 0x101312)
    static let panel = Color(hex: 0x181D1B)
    static let yuksek = Color(hex: 0x232A27)
    static let cizgi = Color(hex: 0x303834)
    static let yazi = Color(hex: 0xF3F2EA)
    static let soluk = Color(hex: 0xA3ACA6)
    static let kirmizi = Color(hex: 0xFF4B3E)
    static let yesil = Color(hex: 0x35C46A)
    static let sari = Color(hex: 0xFFD21F)
    static let mavi = Color(hex: 0x3D9BFF)
    static let koyuYazi = Color(hex: 0x17140A)
    static let seciliSatir = Color(hex: 0x2B2A17)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
                  blue: Double(hex & 255) / 255)
    }
}

extension Font {
    static func numara(_ boyut: CGFloat) -> Font {
        .system(size: boyut, weight: .heavy).width(.condensed).monospacedDigit()
    }
}

struct Dugme: ButtonStyle {
    var ana = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(ana ? Renk.koyuYazi : Renk.yazi)
            .padding(.horizontal, 16)
            .frame(minHeight: 46)
            .background(ana ? Renk.sari : Renk.yuksek, in: RoundedRectangle(cornerRadius: 6))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct Bos: View {
    let baslik: String, aciklama: String
    var body: some View {
        VStack(spacing: 6) {
            Text(baslik).font(.headline).foregroundStyle(Renk.yazi)
            Text(aciklama).foregroundStyle(Renk.soluk).multilineTextAlignment(.center)
        }
        .padding(28)
    }
}

struct IlerlemeCubugu: View {
    let oran: Double
    var renk = Renk.yesil
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Renk.cizgi
                renk.frame(width: g.size.width * min(max(oran, 0), 1))
            }
        }
        .frame(height: 3)
        .clipShape(Capsule())
    }
}

struct AramaKutusu: View {
    let ipucu: String
    @Binding var metin: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Renk.soluk)
            TextField("", text: $metin, prompt: Text(ipucu).foregroundColor(Renk.soluk))
                .foregroundStyle(Renk.yazi)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            if !metin.isEmpty {
                Button { metin = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Renk.soluk) }
                    .accessibilityLabel("Aramayı temizle")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 46)
        .background(Renk.yuksek, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Renk.cizgi))
    }
}

/// Kategori düğmeleri. Çok kategori varsa baştaki düğme hepsini liste olarak açar.
struct Cipler: View {
    let adlar: [String]
    @Binding var secili: String?
    @State private var hepsiAcik = false

    var body: some View {
        ScrollViewReader { kaydir in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if adlar.count > 6 {
                        Button { hepsiAcik = true } label: {
                            Image(systemName: "list.bullet").frame(width: 42, height: 38)
                                .background(Renk.yuksek, in: RoundedRectangle(cornerRadius: 6))
                        }
                        .accessibilityLabel("Bütün kategoriler")
                    }
                    cip("Tümü", nil)
                    ForEach(adlar, id: \.self) { cip($0, $0) }
                }
                .foregroundStyle(Renk.yazi)
                .padding(.horizontal, 14)
            }
            .onChange(of: secili) { yeni in withAnimation { kaydir.scrollTo(yeni ?? "", anchor: .center) } }
        }
        .frame(height: 38)
        .sheet(isPresented: $hepsiAcik) {
            NavigationStack {
                List {
                    satir("Tümü", nil)
                    ForEach(adlar, id: \.self) { satir($0, $0) }
                }
                .navigationTitle("Kategoriler")
                .navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func cip(_ ad: String, _ deger: String?) -> some View {
        let acik = secili == deger
        return Button { secili = deger } label: {
            Text(ad).font(.subheadline.weight(.semibold)).lineLimit(1)
                .padding(.horizontal, 14).frame(height: 38)
                .foregroundStyle(acik ? Renk.zemin : Renk.yazi)
                .background(acik ? Renk.yazi : Renk.yuksek, in: RoundedRectangle(cornerRadius: 6))
        }
        .id(deger ?? "")
        .accessibilityAddTraits(acik ? .isSelected : [])
    }

    private func satir(_ ad: String, _ deger: String?) -> some View {
        Button { secili = deger; hepsiAcik = false } label: {
            HStack {
                Text(ad).foregroundStyle(Renk.yazi)
                Spacer()
                if secili == deger { Image(systemName: "checkmark").foregroundStyle(Renk.sari) }
            }
        }
    }
}

/// Birden çok liste varken hangisinin açık olduğunu gösterir ve değiştirir.
struct ListeSecici: View {
    @EnvironmentObject private var depo: Depo
    var body: some View {
        if depo.kaynaklar.count > 1 {
            Menu {
                Picker("Liste", selection: Binding(get: { depo.seciliListe }, set: { depo.seciliListe = $0 })) {
                    ForEach(depo.kaynaklar) { k in Text(k.ad).tag(String?.some(k.id)) }
                    Text("Tüm listeler birlikte").tag(String?.none)
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "rectangle.stack.fill").foregroundStyle(Renk.mavi)
                    Text(depo.seciliListe.flatMap { depo.kaynak($0)?.ad } ?? "Tüm listeler birlikte")
                        .font(.headline).foregroundStyle(Renk.yazi).lineLimit(1)
                    Image(systemName: "chevron.down").font(.footnote.bold()).foregroundStyle(Renk.soluk)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 34).contentShape(Rectangle())
            }
            .padding(.horizontal, 14)
            .accessibilityHint("Açık listeyi değiştirir")
        }
    }
}
