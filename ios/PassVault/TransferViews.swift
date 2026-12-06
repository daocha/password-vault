import SwiftUI
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins
import VaultCore

/// A transfer being sent: kept through a lock for `TransferPayload.keep` (leaving the app to share the file locks it), and shown again only
/// after unlocking the same vault it was made from.
struct TransferPayload: Identifiable {
    static let keep: TimeInterval = 600
    let id = UUID(); let code: String; let data: Data; let decoy: Bool; let expiresAt = Date().addingTimeInterval(keep)
    /// Built once: the receiver starts over whenever the session id changes, so every frame must come from the same split.
    let frames: TransferFrames.Sender?
    init(code: String, data: Data, decoy: Bool) { self.code = code; self.data = data; self.decoy = decoy; frames = try? TransferFrames.Sender(data) }
}

/// A QR code, one point per module scaled without smoothing.
func qrImage(_ text: String) -> UIImage? {
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(text.utf8); filter.correctionLevel = "L"
    guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)), let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
    return UIImage(cgImage: cg)
}

/// The old phone: an animated QR code of the encrypted transfer, every chunk once and then fresh mixes of them (see `TransferFrames`).
/// The one-time code is shown only on request, and the QR code is hidden while it is, so one photo never holds both.
struct TransferSendView: View {
    let payload: TransferPayload
    @Environment(\.dismiss) var dismiss
    @State private var index = 0
    @State private var showCode = false
    @State private var saving = false
    @State private var saved = false
    var body: some View {
        let frames = payload.frames
        NavigationStack {
            VStack(spacing: 16) {
                Text(L.transfer_instructions)
                    .font(.callout).foregroundStyle(Color.aOnSurfaceVariant).multilineTextAlignment(.center)
                if showCode {
                    VStack(spacing: 12) {
                        Text(L.transfer_code_label).font(.headline)
                        Text(Transfer.display(payload.code)).font(.system(size: 30, weight: .bold, design: .monospaced))
                        Text(L.transfer_code_body).font(.footnote).multilineTextAlignment(.center)
                    }.padding(24).frame(maxWidth: .infinity).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
                } else if let frames, let image = qrImage(frames.frame(index)) {
                    Image(uiImage: image).interpolation(.none).resizable().scaledToFit().padding(12).background(.white, in: RoundedRectangle(cornerRadius: 12))
                    Text(L.transfer_frame(index % frames.count + 1, frames.count)).font(.caption).foregroundStyle(Color.aOnSurfaceVariant)
                } else {
                    Text(L.transfer_too_large).multilineTextAlignment(.center)
                }
                Button(showCode ? L.transfer_hide_code : L.transfer_show_code) { showCode.toggle() }.buttonStyle(.borderedProminent).foregroundStyle(Color.aOnPrimary)
                Button(L.transfer_save_file) { saving = true }
                Text(L.transfer_keep_hint).font(.footnote).foregroundStyle(Color.aOnSurfaceVariant).multilineTextAlignment(.center)
                if saved { Text(L.transfer_saved).font(.footnote).foregroundStyle(Color.aOnSurfaceVariant).multilineTextAlignment(.center) }
                Spacer()
            }
            .padding()
            .navigationTitle(L.transfer_send).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(L.main_done) { dismiss() } }
            // As on Android: any frame helps the receiver, so one it skips costs nothing, and a fast camera reads more.
            .onReceive(Timer.publish(every: 0.15, on: .main, in: .common).autoconnect()) { _ in if !showCode && frames != nil { index += 1 } }
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            // A transfer file is not a backup: its code is shown once and not kept, so it does not count toward the backup reminder.
            .fileExporter(isPresented: $saving, document: ExportDocument(data: payload.data), contentType: .data, defaultFilename: exportFileName("pvtransfer").replacingOccurrences(of: "passvault_", with: "passvault_transfer_")) { result in
                if case .success = result { saved = true }
            }
        }
    }
}

/// The new phone: scans the old phone's looping QR code, frames in any order, until the whole encrypted transfer has arrived.
struct TransferReceiveView: View {
    let done: (Data) -> Void
    @Environment(\.dismiss) var dismiss
    @State private var collector = TransferFrames.Collector()
    @State private var received = 0
    @State private var total = 0
    @State private var finished = false
    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text(L.transfer_receive_body).font(.callout).foregroundStyle(Color.aOnSurfaceVariant).multilineTextAlignment(.center)
                QRScannerView(onCode: { text in
                    guard !finished, collector.add(text) else { return }
                    received = collector.received; total = collector.total
                    if let data = collector.result() { finished = true; done(data) }
                }, continuous: true).aspectRatio(1, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12))
                Text(L.transfer_distance_hint)
                    .font(.footnote).foregroundStyle(Color.aOnSurfaceVariant).multilineTextAlignment(.center)
                if total == 0 { Text(L.transfer_waiting) } else {
                    ProgressView(value: Double(received), total: Double(total))
                    Text(L.transfer_received(received, total))
                }
                Spacer()
            }
            .padding()
            .navigationTitle(L.transfer_receive).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L.main_cancel) { dismiss() } } }
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        }
    }
}
