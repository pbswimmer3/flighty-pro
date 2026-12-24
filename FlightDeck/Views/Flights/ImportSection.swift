import AVFoundation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

/// What an import read, handed to `ImportReviewView`.
struct ImportedFlights: Identifiable {
    let id = UUID()
    var drafts: [FlightDraft]
}

/// What the ways to bring in a flight are doing, and which of their pages is open.
@MainActor
final class FlightImport: ObservableObject {
    @Published var photo: PhotosPickerItem?
    @Published var isScanning = false
    @Published var isPickingFile = false
    @Published var isPasting = false
    @Published private(set) var isWorking = false
    @Published private(set) var problem: String?
    /// Nothing is added from here: every path ends on the review screen.
    @Published var found: ImportedFlights?

    func run(_ work: () async throws -> [FlightDraft]) async {
        problem = nil
        isWorking = true
        defer { isWorking = false }
        do { finish(try await work()) } catch {
            // Backing out of the file picker isn't a problem to report.
            if (error as? CocoaError)?.code != .userCancelled { problem = error.localizedDescription }
        }
    }

    /// A sheet can't open while another is still closing.
    func finish(_ drafts: [FlightDraft]) {
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            found = ImportedFlights(drafts: drafts)
        }
    }
}

/// The ways to bring in a flight without typing it. The pages they open are in
/// `importPages`.
struct ImportSection: View {
    @ObservedObject var work: FlightImport

    var body: some View {
        Section {
            if DataScannerViewController.isSupported {
                Button { work.isScanning = true } label: { Label("Scan Boarding Pass", systemImage: "barcode.viewfinder") }
            }
            PhotosPicker(selection: $work.photo, matching: .images) {
                Label("Photo or Screenshot", systemImage: "photo")
            }
            Button { Task { await work.run { try await FlightImporter.draftsFromCalendar() } } } label: {
                Label("Find in Calendar", systemImage: "calendar")
            }
            Button { work.isPasting = true } label: { Label("Paste Confirmation", systemImage: "doc.on.clipboard") }
            Button { work.isPickingFile = true } label: { Label("Open a File", systemImage: "folder") }
        } header: {
            Text("Bring it in").foregroundStyle(Theme.textSecondary)
        } footer: {
            if work.isWorking {
                Text("Reading…").foregroundStyle(Theme.textSecondary)
            } else if let problem = work.problem {
                Text(problem).foregroundStyle(Theme.textPrimary)
            } else {
                Text("Read on this iPhone only. Your name and confirmation code aren't kept.").foregroundStyle(Theme.textSecondary)
            }
        }
        .disabled(work.isWorking)
    }
}

extension View {
    /// The pages `ImportSection` opens. They belong on the whole screen: what is
    /// set on a section goes to each of its rows, and with one page asked for
    /// by several rows iOS closed it again, and the screen under it as well.
    func importPages(_ work: FlightImport) -> some View { modifier(ImportPages(work: work)) }
}

private struct ImportPages: ViewModifier {
    @ObservedObject var work: FlightImport

    /// A pass has two types: a folder on a Mac, and the one file people are sent.
    private static let fileTypes: [UTType] = [
        UTType("com.apple.pkpass-data"), UTType("com.apple.pkpass"), UTType("com.apple.ical.ics"), .pdf, .plainText,
    ].compactMap { $0 }

    func body(content: Content) -> some View {
        content
            .onChange(of: work.photo) { _, item in
                guard let item else { return }
                work.photo = nil
                Task {
                    await work.run {
                        guard let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data)
                        else { throw FlightImporter.Problem.unreadableFile }
                        return try await FlightImporter.drafts(fromImage: image)
                    }
                }
            }
            .fileImporter(isPresented: $work.isPickingFile, allowedContentTypes: Self.fileTypes) { result in
                Task { await work.run { try FlightImporter.drafts(fromFile: result.get()) } }
            }
            .sheet(isPresented: $work.isScanning) {
                BoardingPassScanner { payload in
                    let drafts = FlightImporter.drafts(fromBarcode: payload)
                    guard !drafts.isEmpty else { return false }
                    work.isScanning = false
                    work.finish(drafts)
                    return true
                }
            }
            .sheet(isPresented: $work.isPasting) {
                PasteView { text in
                    work.isPasting = false
                    Task { await work.run { try FlightImporter.drafts(fromText: text, source: .pastedText) } }
                }
            }
    }
}

// MARK: - Camera

private struct BoardingPassScanner: View {
    /// Returns whether the barcode was a boarding pass.
    let onBarcode: (String) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var sawSomethingElse = false
    /// Nil until iOS has answered.
    @State private var cameraAllowed: Bool?

    var body: some View {
        NavigationStack {
            Group {
                if cameraAllowed == nil {
                    Color.black.ignoresSafeArea()
                } else if cameraAllowed == true, DataScannerViewController.isAvailable {
                    ScannerController { sawSomethingElse = !onBarcode($0) }
                        .ignoresSafeArea(edges: .bottom)
                        .overlay(alignment: .bottom) {
                            Text(sawSomethingElse ? "That code isn't a boarding pass." : "Point at the barcode on your boarding pass.")
                                .scaledFont(15, weight: .semibold)
                                .padding(12)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                                .padding(24)
                        }
                } else {
                    ContentUnavailableView("Camera is off", systemImage: "camera",
                                           description: Text("Allow the camera for Flight Dash in iOS Settings, or use a photo of the pass instead."))
                }
            }
            // Without asking first, the scanner reports itself unavailable and
            // iOS Settings has no camera switch to turn on.
            .task { cameraAllowed = await AVCaptureDevice.requestAccess(for: .video) }
            .navigationTitle("Scan Boarding Pass")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } } }
        }
    }
}

private struct ScannerController: UIViewControllerRepresentable {
    let onBarcode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.pdf417, .aztec, .qr, .dataMatrix])],
            isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        controller.stopScanning()
    }
    func makeCoordinator() -> Coordinator { Coordinator(onBarcode: onBarcode) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onBarcode: (String) -> Void
        init(onBarcode: @escaping (String) -> Void) { self.onBarcode = onBarcode }

        func dataScanner(_ scanner: DataScannerViewController, didAdd added: [RecognizedItem], allItems: [RecognizedItem]) {
            for case .barcode(let code) in added {
                if let payload = code.payloadStringValue { onBarcode(payload) }
            }
        }
    }
}

// MARK: - Paste

private struct PasteView: View {
    let onDone: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Copy the whole confirmation email, then paste it here.")
                    .scaledFont(15)
                    .foregroundStyle(Theme.textSecondary)
                PasteButton(payloadType: String.self) { text = $0.joined(separator: "\n") }
                TextEditor(text: $text)
                    .scaledFont(15)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radiusInner))
                    .accessibilityLabel("Confirmation text")
            }
            .padding()
            .background(Theme.background)
            .navigationTitle("Paste Confirmation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Find Flights") { onDone(text) }.disabled(text.count < 5)
                }
            }
        }
    }
}
