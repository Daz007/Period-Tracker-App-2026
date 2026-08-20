import SwiftUI
import CoreImage.CIFilterBuiltins

/// Renders a pairing URL as a QR code. Generated on device, from a secret that
/// is never uploaded — the code on screen *is* the out-of-band channel.
struct QRCodeView: View {
    let url: URL
    var size: CGFloat = 220

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
            } else {
                RoundedRectangle(cornerRadius: Theme.Radius.control)
                    .fill(Theme.Color.neutral)
                    .overlay(Image(systemName: "qrcode").font(.largeTitle).foregroundStyle(Theme.Color.inkSoft))
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(Text("pairing.qr.a11y"))
    }

    private var image: UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
