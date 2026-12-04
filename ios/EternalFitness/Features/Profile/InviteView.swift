import CoreImage.CIFilterBuiltins
import SwiftUI

/// Brings someone onto this server: a code to scan in person, or a link to
/// send. Either opens Eternal with the address filled in; they still sign in
/// with an account the server's admin gave them.
struct InviteView: View {
    let server: URL

    private var link: URL? { Session.inviteURL(for: server) }

    var body: some View {
        List {
            Section {
                if let link, let code = Self.qrCode(for: link.absoluteString) {
                    Image(uiImage: code)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 240)
                        .padding(16)
                        .background(.white, in: .rect(cornerRadius: 16, style: .continuous))
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                        .accessibilityLabel("Invite code for \(server.host() ?? "this server")")
                }
            } footer: {
                Text("Scan with the iPhone camera. Eternal opens with \(server.host() ?? "this server") filled in.")
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }

            if let link {
                Section {
                    ShareLink(item: link, message: Text("Train with me on Eternal. Open this on your iPhone with the app installed.")) {
                        Label("Send invite link", systemImage: "square.and.arrow.up")
                    }
                } footer: {
                    Text("They'll still need an account on the server to sign in.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Invite")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Black on white at whole-pixel scale: a QR code needs hard edges and
    /// its quiet zone, whatever the app's appearance.
    static func qrCode(for text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
