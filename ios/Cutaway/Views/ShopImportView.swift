import PhotosUI
import SwiftUI
import UIKit
import Vision
import WebKit

/// What a shop's page or a screenshot told us about a product, before you check it and save it.
struct ProductDraft {
    var name = ""
    var shop: String?
    var link: String?
    var price: String?
    var size = DimensionParser.Size()
    var photo: UIImage?
    var shopModelURL: URL?
    /// What the size was read from, to show next to it.
    var foundIn = ""
}

/// Add something you're thinking of buying: paste a link (the page opens here, and Cutaway reads it) or pick a
/// screenshot. Nothing is sent anywhere: the page loads on this iPhone, like in Safari.
struct ShopImportView: View {
    var units: UnitSystem
    var onSaved: (Product) -> Void
    @Environment(\.dismiss) var dismiss
    @State var link = ""
    @State var path: [Route] = []
    @State var picked: PhotosPickerItem?
    @State var reading = false
    @State var problem: String?

    enum Route: Hashable {
        case browse(URL)
        case confirm(Int)
    }
    @State var drafts: [ProductDraft] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    HStack {
                        TextField("Paste the product's link", text: $link)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .submitLabel(.go).onSubmit(open)
                        PasteButton(payloadType: String.self) { strings in
                            if let s = strings.first { link = s; DispatchQueue.main.async { open() } }
                        }
                        .labelStyle(.iconOnly).buttonBorderShape(.capsule).tint(Theme.pen)
                    }
                    Button("Open the page") { open() }.disabled(url(from: link) == nil)
                } header: { Text("From a shop's website") } footer: {
                    Text("The page opens here. Cutaway reads the name, photo and size, and the shop's 3D model if it has one.")
                }
                Section {
                    PhotosPicker(selection: $picked, matching: .images) {
                        Label(reading ? "Reading the picture…" : "Choose a screenshot or photo", systemImage: "photo.on.rectangle")
                    }
                    .disabled(reading)
                } header: { Text("From a screenshot") } footer: {
                    Text("A screenshot of the product with its size in it: Cutaway reads the numbers and cuts the product out of the picture, on this iPhone.")
                }
                if let p = problem {
                    Section { Text(p).foregroundStyle(.secondary) }
                }
            }
            .onDesk()
            .navigationTitle("From a shop")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .navigationDestination(for: Route.self) { r in
                switch r {
                case .browse(let u):
                    ShopBrowser(start: u) { draft in
                        drafts.append(draft)
                        path.append(.confirm(drafts.count - 1))
                    }
                case .confirm(let i):
                    ProductConfirmView(draft: drafts[i], units: units) { product in onSaved(product); dismiss() }
                }
            }
            .onChange(of: picked) { _, item in
                guard let item = item else { return }
                reading = true
                Task {
                    let data = try? await item.loadTransferable(type: Data.self)
                    var draft: ProductDraft? = nil
                    if let image = data.flatMap({ UIImage(data: $0) }) { draft = await ScreenshotReader.read(image) }
                    let found = draft
                    await MainActor.run {
                        reading = false
                        picked = nil
                        if let d = found { drafts.append(d); path.append(.confirm(drafts.count - 1)) }
                        else { problem = "That picture couldn't be read." }
                    }
                }
            }
        }
    }

    private func url(from s: String) -> URL? {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = t.range(of: #"https?://\S+"#, options: .regularExpression) { t = String(t[r]) }
        else if !t.isEmpty && !t.contains(" ") && t.contains(".") { t = "https://" + t }
        guard let u = URL(string: t), u.scheme?.hasPrefix("http") == true, u.host != nil else { return nil }
        return u
    }

    private func open() {
        guard let u = url(from: link) else { problem = "That doesn't look like a web link."; return }
        problem = nil
        path.append(.browse(u))
    }
}

/// The shop's page, loaded here. "Use this product" reads it.
struct ShopBrowser: View {
    var start: URL
    var onRead: (ProductDraft) -> Void
    @StateObject var model = BrowserModel()

    var body: some View {
        WebView(model: model, start: start)
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle(model.title.isEmpty ? (start.host ?? "") : model.title)
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 6) {
                    if let p = model.problem { Text(p).font(.footnote).foregroundStyle(.secondary) }
                    Button { model.read { onRead($0) } } label: {
                        Text(model.reading ? "Reading the page…" : "Use this product")
                    }
                    .buttonStyle(TapeButtonStyle())
                    .disabled(model.loading || model.reading)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(Theme.desk)
                .overlay(alignment: .top) { Rectangle().fill(Theme.rule).frame(height: 1) }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if model.loading { ProgressView().controlSize(.small) }
                }
            }
    }
}

final class BrowserModel: NSObject, ObservableObject, WKNavigationDelegate {
    @Published var title = ""
    @Published var loading = true
    @Published var reading = false
    @Published var problem: String?
    weak var webView: WKWebView?
    /// The shop's own site, once its page has loaded (a shortened link may go through others on the way).
    private var home: String?

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { loading = true }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
        title = webView.title ?? ""
        if home == nil { home = webView.url?.host.map(Site.name) }
    }

    /// This is for reading one shop's product, not for browsing the web: links that lead to another site don't open.
    @objc(webView:decidePolicyForNavigationAction:decisionHandler:)
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard action.targetFrame?.isMainFrame != false, let u = action.request.url else { decisionHandler(.allow); return }
        let web = u.scheme == "https" || u.scheme == "http" || u.scheme == "about"
        if web, home == nil || u.scheme == "about" || u.host.map(Site.name) == home { decisionHandler(.allow); return }
        decisionHandler(.cancel)
        loading = false
        if action.navigationType == .linkActivated { problem = "That leads to another website. To read a product there, go back and paste its link." }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { loading = false }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loading = false; problem = "The page didn't load: \(error.localizedDescription)"
    }

    /// Reads the page: its structured product data if it has any, the words around its sizes, its photo and AR model.
    func read(done: @escaping (ProductDraft) -> Void) {
        guard let web = webView else { return }
        reading = true
        problem = nil
        web.evaluateJavaScript(PageReader.script) { result, _ in
            let page = (result as? String).flatMap { $0.data(using: .utf8) }.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            var first = PageReader.draft(from: page ?? [:], url: web.url)
            if first.name.isEmpty { first.name = web.title ?? "" }
            let base = first
            let imageURL = (page?["image"] as? String).flatMap { URL(string: $0, relativeTo: web.url) }
            Task {
                var draft = base
                if let u = imageURL, let got = try? await URLSession.shared.data(from: u), let img = UIImage(data: got.0) {
                    draft.photo = await ScreenshotReader.lift(img) ?? img
                }
                let ready = draft
                await MainActor.run {
                    self.reading = false
                    if !ready.size.footprint && ready.name.isEmpty { self.problem = "Couldn't find a product on this page. Scroll to its size and try again, or type it in." }
                    done(ready)
                }
            }
        }
    }
}

/// Which website an address belongs to: "www.shop.co.uk" and "m.shop.co.uk" are both "shop.co.uk".
enum Site {
    static func name(_ host: String) -> String {
        let parts = host.lowercased().split(separator: ".").map(String.init)
        guard parts.count > 2 else { return parts.joined(separator: ".") }
        let shared: Set<String> = ["co", "com", "org", "net", "gov", "ac", "edu", "gen", "ne", "or"]
        let two = parts[parts.count - 1].count == 2 && shared.contains(parts[parts.count - 2])
        return parts.suffix(two ? 3 : 2).joined(separator: ".")
    }
}

struct WebView: UIViewRepresentable {
    @ObservedObject var model: BrowserModel
    var start: URL
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()          // no cookies kept: nothing about your browsing stays
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = model
        web.allowsBackForwardNavigationGestures = true
        model.webView = web
        web.load(URLRequest(url: start))
        return web
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// Turns what a page says about itself into a draft product.
enum PageReader {
    static let script = """
    (function(){
      function txt(el){ return ((el && (el.innerText || el.textContent)) || '').replace(/\\s+/g,' ').trim(); }
      function meta(p){ var m = document.querySelector('meta[property="'+p+'"], meta[name="'+p+'"]'); return m ? (m.getAttribute('content')||'') : ''; }
      var out = {title: meta('og:title') || document.title || '', image: meta('og:image') || meta('twitter:image') || '',
                 price: meta('product:price:amount') || meta('og:price:amount') || '', currency: meta('product:price:currency') || meta('og:price:currency') || '',
                 ld: [], text: '', ar: ''};
      document.querySelectorAll('script[type="application/ld+json"]').forEach(function(s){
        try {
          var data = JSON.parse(s.textContent);
          var list = Array.isArray(data) ? data : (data['@graph'] || [data]);
          list.forEach(function(d){
            if (!d) return;
            var t = d['@type']; t = Array.isArray(t) ? t.join(' ') : (t || '');
            if (/Product/i.test(t)) out.ld.push({name: d.name || '', image: d.image || '', width: d.width || null, depth: d.depth || null,
              height: d.height || null, size: d.size || null, props: d.additionalProperty || null, offers: d.offers || null,
              description: String(d.description || '').slice(0, 3000)});
          });
        } catch (e) {}
      });
      var re = /(dimension|measurement|size|width|depth|height|length|overall|specification|product details|abmessung|maße|dimensions)/i;
      var seen = {}, chunks = [], total = 0;
      var nodes = document.querySelectorAll('h1,h2,h3,h4,dt,dd,th,td,tr,li,p,span,div,section');
      for (var i = 0; i < nodes.length && total < 15000; i++) {
        var el = nodes[i];
        if (el.children.length > 14) continue;
        var t = txt(el);
        if (t.length < 4 || t.length > 900 || !/\\d/.test(t) || !re.test(t) || seen[t]) continue;
        seen[t] = 1; chunks.push(t); total += t.length;
      }
      out.text = chunks.join('\\n');
      var a = document.querySelector('a[rel="ar"]');
      if (a && a.href) out.ar = a.href;
      var mv = document.querySelector('model-viewer[ios-src]');
      if (!out.ar && mv) { try { out.ar = new URL(mv.getAttribute('ios-src'), location.href).href; } catch (e) {} }
      return JSON.stringify(out);
    })();
    """

    static func draft(from page: [String: Any], url: URL?) -> ProductDraft {
        var d = ProductDraft()
        d.link = url?.absoluteString
        d.shop = url?.host.map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 }
        let ld = (page["ld"] as? [[String: Any]])?.first
        d.name = (ld?["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (page["title"] as? String) ?? ""
        d.name = clean(d.name, shop: d.shop)
        if let p = page["price"] as? String, !p.isEmpty { d.price = [page["currency"] as? String, p].compactMap { $0 }.joined(separator: " ") }
        else if let offers = ld?["offers"] {
            let o = (offers as? [String: Any]) ?? (offers as? [[String: Any]])?.first
            if let price = o?["price"] { d.price = [o?["priceCurrency"] as? String, "\(price)"].compactMap { $0 }.joined(separator: " ") }
        }
        // structured sizes first: schema.org QuantitativeValue, or "200 cm" strings
        var size = DimensionParser.Size()
        func quantity(_ v: Any?) -> Double? {
            if let s = v as? String { return DimensionParser.labelled("w " + s).width ?? DimensionParser.number(s).map { $0 / 100 } }
            if let n = v as? Double { return n / 100 }
            if let q = v as? [String: Any], let value = q["value"] {
                let n = (value as? Double) ?? Double("\(value)") ?? 0
                let code = ((q["unitCode"] as? String) ?? (q["unitText"] as? String) ?? "CMT").uppercased()
                let k: Double = ["MMT": 0.001, "MM": 0.001, "CMT": 0.01, "CM": 0.01, "MTR": 1, "M": 1, "INH": 0.0254, "IN": 0.0254, "FOT": 0.3048, "FT": 0.3048][code] ?? 0.01
                return n * k
            }
            return nil
        }
        size.width = quantity(ld?["width"]); size.depth = quantity(ld?["depth"]); size.height = quantity(ld?["height"])
        var words = [page["text"] as? String, ld?["description"] as? String].compactMap { $0 }.joined(separator: "\n")
        if let props = ld?["props"] as? [[String: Any]] {
            words = props.map { "\($0["name"] ?? ""): \($0["value"] ?? "") \($0["unitText"] ?? "")" }.joined(separator: "\n") + "\n" + words
        }
        if !size.complete {
            let found = DimensionParser.parse(words)
            size.width = size.width ?? found.width; size.depth = size.depth ?? found.depth; size.height = size.height ?? found.height
            d.foundIn = found.count > 0 ? "Read from the page" : ""
        } else {
            d.foundIn = "From the page's product data"
        }
        d.size = size
        if let ar = page["ar"] as? String, ar.lowercased().contains(".usdz"), let u = URL(string: ar) { d.shopModelURL = u }
        return d
    }

    /// "Sofa Name | Shop" or "Sofa Name - Shop" becomes "Sofa Name".
    static func clean(_ name: String, shop: String?) -> String {
        var n = name.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        for sep in [" | ", " - ", " – ", " — ", " : "] {
            let parts = n.components(separatedBy: sep)
            if parts.count > 1, let first = parts.first, first.count >= 4 { n = first; break }
        }
        return String(n.prefix(60))
    }
}

/// Reads a screenshot on this iPhone: the words (for a size), and the product lifted off its background.
enum ScreenshotReader {
    static func read(_ image: UIImage) async -> ProductDraft {
        var d = ProductDraft()
        let lines = await text(in: image)
        d.size = DimensionParser.parse(lines.joined(separator: "\n"))
        d.foundIn = d.size.count > 0 ? "Read from the picture" : ""
        // a name: the first line with a few words and no numbers, near the top
        d.name = lines.first { l in l.count >= 6 && l.count <= 60 && l.range(of: #"\d"#, options: .regularExpression) == nil && l.contains(" ") } ?? ""
        d.photo = await lift(image) ?? image
        return d
    }

    static func text(in image: UIImage) async -> [String] {
        guard let cg = image.cgImage else { return [] }
        return await Task.detached(priority: .userInitiated) { () -> [String] in
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = true
            try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
            return (req.results ?? [])
                .sorted { $0.boundingBox.maxY > $1.boundingBox.maxY }
                .compactMap { $0.topCandidates(1).first?.string }
        }.value
    }

    /// The main thing in a picture, cut out (Vision's subject lifting). Nil where that isn't available.
    static func lift(_ image: UIImage) async -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        let req = VNGenerateForegroundInstanceMaskRequest()
        do {
            try handler.perform([req])
            guard let obs = req.results?.first else { return nil }
            let buffer = try obs.generateMaskedImage(ofInstances: obs.allInstances, from: handler, croppedToInstancesExtent: true)
            let ci = CIImage(cvPixelBuffer: buffer)
            guard let out = CIContext().createCGImage(ci, from: ci.extent) else { return nil }
            return UIImage(cgImage: out)
        } catch {
            return nil
        }
    }

    /// The average colour of a picture's visible, not-white pixels: the product's main colour.
    static func mainColour(_ image: UIImage) -> [Double]? {
        guard let cg = image.cgImage else { return nil }
        let w = 32, h = 32
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var sum = [0.0, 0.0, 0.0], n = 0.0
        for i in stride(from: 0, to: px.count, by: 4) {
            let a = Double(px[i + 3]) / 255
            guard a > 0.6 else { continue }
            let r = Double(px[i]) / 255 / a, g = Double(px[i + 1]) / 255 / a, b = Double(px[i + 2]) / 255 / a
            if r > 0.93 && g > 0.93 && b > 0.93 { continue }         // the white of a shop's background
            sum[0] += r; sum[1] += g; sum[2] += b; n += 1
        }
        guard n > 8 else { return nil }
        return sum.map { min(1, $0 / n) }
    }
}

/// Check what was read, fix it, and save it to your things.
struct ProductConfirmView: View {
    var draft: ProductDraft
    var units: UnitSystem
    var onSaved: (Product) -> Void
    @State var name = ""
    @State var kind: ItemKind = .box
    @State var w: Double?
    @State var d: Double?
    @State var h: Double?
    @State var saving = false

    private var factor: Double { units == .imperial ? 0.0254 : 0.01 }
    private var unitWord: String { units == .imperial ? "in" : "cm" }

    var body: some View {
        Form {
            if let photo = draft.photo {
                Section {
                    Image(uiImage: photo).resizable().scaledToFit().frame(maxHeight: 180).frame(maxWidth: .infinity)
                        .listRowBackground(Color.white)
                }
            }
            Section {
                TextField("Name", text: $name)
                Picker("It's a", selection: $kind) {
                    ForEach(ItemKind.allCases.filter { $0 != .stairs }, id: \.self) { Text($0.title).tag($0) }
                }
            }
            Section {
                row("Width", $w)
                row("Depth", $d)
                row("Height", $h)
            } header: { Text("Size") } footer: {
                Text(draft.foundIn.isEmpty ? "Couldn't find the size: copy it from the page (width, depth, height)." :
                        "\(draft.foundIn). Check it against the page: shops write sizes in different orders.")
            }
            if draft.price != nil || draft.shop != nil {
                Section {
                    if let p = draft.price { LabeledContent("Price", value: p) }
                    if let s = draft.shop { LabeledContent("Shop", value: s) }
                    if draft.shopModelURL != nil { Label("The shop has a 3D model: Cutaway will use it.", systemImage: "arkit").font(.footnote) }
                }
            }
        }
        .onDesk()
        .doneOverKeyboard()
        .navigationTitle("Check the size")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(saving ? "Saving…" : "Add") { save() }.disabled(!valid || saving)
            }
        }
        .onAppear(perform: fill)
    }

    private var valid: Bool { (w ?? 0) > 0 && (d ?? 0) > 0 && !name.trimmingCharacters(in: .whitespaces).isEmpty }

    private func row(_ label: String, _ value: Binding<Double?>) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("0", value: value, format: .number.precision(.fractionLength(0...1)))
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90)
            Text(unitWord).foregroundStyle(.secondary)
        }
    }

    private func fill() {
        guard name.isEmpty else { return }
        name = draft.name
        kind = Products.guessKind(draft.name)
        var s = draft.size
        // beds are narrower than they are long; sofas, desks and units are wider than deep
        if let a = s.width, let b = s.depth {
            if kind == .bed && a > b { s.width = b; s.depth = a }
            if [.sofa, .storage, .tv, .table].contains(kind) && b > a * 1.4 { s.width = b; s.depth = a }
        }
        w = s.width.map { ($0 / factor * 10).rounded() / 10 }
        d = s.depth.map { ($0 / factor * 10).rounded() / 10 }
        h = s.height.map { ($0 / factor * 10).rounded() / 10 }
    }

    private func save() {
        guard let w = w, let d = d else { return }
        saving = true
        var p = Product(name: name.trimmingCharacters(in: .whitespaces), shop: draft.shop, link: draft.link, price: draft.price,
                        width: w * factor, depth: d * factor, height: (h ?? (kind == .rug ? 1 : 80)) * factor, kind: kind)
        if let photo = draft.photo {
            p.photo = Products.shared.store(photo: photo, for: p.id)
            p.colour = ScreenshotReader.mainColour(photo)
        }
        let product = p
        Task {
            var result = product
            if let u = draft.shopModelURL, let got = try? await URLSession.shared.download(from: u) {
                let name = "\(product.id.uuidString).usdz"
                let dest = Products.shared.folder.appendingPathComponent(name)
                try? FileManager.default.removeItem(at: dest)
                do { try FileManager.default.moveItem(at: got.0, to: dest); result.shopModel = name } catch {}
            }
            let saved = result
            await MainActor.run {
                Products.shared.save(saved)
                onSaved(saved)
            }
        }
    }
}
