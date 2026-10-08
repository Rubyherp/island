import SwiftUI

struct AudioSpectrumStatus: View {
    @ObservedObject var spectrum: AudioSpectrum
    let retry: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(spectrum.receivingAudio ? Color.green : Color.secondary).frame(width: 5, height: 5)
            Text(spectrum.status).font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Retry", action: retry).buttonStyle(.plain).font(.system(size: 11, weight: .medium)).accessibilityLabel("Retry audio access")
        }
    }
}
