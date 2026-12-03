import SummitCore
import SwiftUI
import UniformTypeIdentifiers

struct ImportView: View {
    @Environment(AppModel.self) private var model
    @State private var results: [ImportResult] = []
    @State private var showPicker = false
    @State private var targeted = false

    struct ImportResult: Identifiable {
        let id = UUID()
        let fileName: String
        let summary: ImportSummary?
        let error: String?
    }

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 12) {
                Image(systemName: "square.and.arrow.down.on.square").font(.system(size: 40)).foregroundStyle(.secondary)
                Text("Drop bank exports here").font(.title3.weight(.semibold))
                Text("CSV files from ING, Revolut, Knab or bunq. Re-importing the same file is safe — duplicates are skipped.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Choose files…") { showPicker = true }.controlSize(.large)
            }
            .frame(maxWidth: .infinity, minHeight: 220)
            .background(RoundedRectangle(cornerRadius: 14).strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8]))
                .foregroundStyle(targeted ? Color.accentColor : Color.secondary.opacity(0.4)))
            .dropDestination(for: URL.self) { urls, _ in run(urls); return true } isTargeted: { targeted = $0 }

            if !results.isEmpty {
                List(results) { r in
                    HStack(alignment: .top) {
                        Image(systemName: r.error == nil ? "checkmark.circle.fill" : "xmark.octagon.fill")
                            .foregroundStyle(r.error == nil ? .green : .red)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.fileName).bold()
                            if let s = r.summary {
                                Text("\(s.institution.label) · \(s.accounts.joined(separator: ", "))")
                                Text("\(s.inserted) new, \(s.duplicates) already imported").foregroundStyle(.secondary)
                            }
                            if let e = r.error { Text(e).foregroundStyle(.red) }
                        }
                    }
                }
                .frame(minHeight: 160)
            }
            Spacer()
            howTo
        }
        .padding(24)
        .navigationTitle("Import")
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.commaSeparatedText, .plainText, .text],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { run(urls) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .importURLs)) { note in
            if let urls = note.object as? [URL] { run(urls) }
        }
    }

    private var howTo: some View {
        GroupBox("Where to find the export") {
            VStack(alignment: .leading, spacing: 6) {
                Text("**ING** – Mijn ING → account → Download transactions → CSV (semicolon).")
                Text("**Revolut** – App → account → Statement → Excel/CSV.")
                Text("**Knab** – Online banking → Transactions → Export → CSV.")
                Text("**bunq** – App → account → Export statement → CSV.")
            }
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
    }

    private func run(_ urls: [URL]) {
        guard let db = model.db else { return }
        let svc = ImportService(db)
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let s = try svc.importFile(at: url)
                results.insert(ImportResult(fileName: url.lastPathComponent, summary: s, error: nil), at: 0)
            } catch {
                results.insert(ImportResult(fileName: url.lastPathComponent, summary: nil, error: error.localizedDescription), at: 0)
            }
        }
        model.changed()
    }
}
