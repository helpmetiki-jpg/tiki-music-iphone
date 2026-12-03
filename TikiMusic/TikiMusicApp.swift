import SwiftUI

@main
@MainActor
struct TikiMusicApp: App {
    var body: some Scene {
        WindowGroup { TikiMusicRootView() }
    }
}

@MainActor
private struct TikiMusicRootView: View {
    @StateObject private var model = TikiWebViewModel()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if model.isConfiguring {
                connectionForm
            } else {
                TikiWebView(model: model).ignoresSafeArea()
                if let message = model.errorMessage {
                    connectionError(message)
                } else if model.isLoading {
                    ProgressView("Opening Music…")
                        .padding(20)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
        .preferredColorScheme(.dark)
        .alert("Audio setup", isPresented: Binding(
            get: { model.audioNotice != nil },
            set: { if !$0 { model.audioNotice = nil } }
        )) {
            Button("OK", role: .cancel) { model.audioNotice = nil }
        } message: {
            Text(model.audioNotice ?? "")
        }
    }

    private var connectionForm: some View {
        VStack(alignment: .leading, spacing: 20) {
            Image(systemName: "music.note")
                .font(.system(size: 38))
                .foregroundStyle(.yellow)
            Text("Tiki Music").font(.largeTitle.bold())
            Text("Enter your Tiki server's HTTPS address. You'll sign in using its existing sign-in page.")
                .foregroundStyle(.secondary)
            TextField("https://your-tiki-server", text: $model.address)
                .textContentType(.URL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
                .submitLabel(.go)
                .onSubmit(model.connect)
                .accessibilityLabel("Tiki server address")
            if let message = model.errorMessage {
                Text(message).foregroundStyle(.red).accessibilityAddTraits(.isStaticText)
            }
            Button("Open Music", action: model.connect)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(model.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .frame(maxWidth: 440, alignment: .leading)
        .padding(24)
    }

    private func connectionError(_ message: String) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "wifi.exclamationmark").font(.largeTitle)
            Text(message).multilineTextAlignment(.center)
            Button("Retry", action: model.retry).buttonStyle(.borderedProminent)
            Button("Change server", action: model.changeAddress)
        }
        .padding(28)
        .frame(maxWidth: 400)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .padding(20)
    }
}
