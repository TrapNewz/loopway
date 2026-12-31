import SwiftUI
import UniformTypeIdentifiers

/// Three short steps: import, allow the VPN, connect.
struct WelcomeScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @Environment(\.insets) private var insets
    @State private var isShowingHow = false

    private enum Step: Int, CaseIterable { case bring, allow, connect }

    private var step: Step { !model.canConnect ? .bring : !model.isInstalled ? .allow : .connect }

    var body: some View {
        GeometryReader { area in
            ScrollView {
                VStack(spacing: 0) {
                    NameMark().padding(.top, 20)
                    Spacer(minLength: 24)
                    picture(area.size)
                    Spacer(minLength: 28)
                    VStack(spacing: 14) {
                        Text(t("welcome.\(name).title")).font(.headline1).accessibilityAddTraits(.isHeader)
                            .accessibilityLabel("\(t("welcome.step", step.rawValue + 1)). \(t("welcome.\(name).title"))")
                        Text(text).foregroundStyle(palette[.onSurfaceVariant]).lineSpacing(4)
                    }
                    .multilineTextAlignment(.center)
                    .id(step)
                    .transition(Motion.isReduced ? .opacity : .asymmetric(insertion: .offset(x: 60).combined(with: .opacity), removal: .offset(x: -60).combined(with: .opacity)))
                    Spacer(minLength: 28)
                    buttons
                    steps.padding(.top, 8)
                }
                .frame(maxWidth: 480)
                .padding(.horizontal, 28)
                .padding(.top, insets.top)
                .padding(.bottom, insets.bottom + 16)
                .frame(maxWidth: .infinity, minHeight: area.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .animation(Motion.slow, value: step)
        .onChange(of: model.phase) { _, phase in
            guard phase == .connected else { return }
            Task {
                // Long enough to see that it worked.
                try? await Task.sleep(for: .seconds(1.4))
                withAnimation(Motion.slow) { model.hasStarted = true }
            }
        }
        .sheet(isPresented: $isShowingHow) {
            Themed(look: model.look) {
                ScrollView {
                    VStack(spacing: 12) {
                        HowTo()
                        Button(t("close")) { isShowingHow = false }.buttonStyle(MaterialButton(kind: .text, isWide: true)).accessibilityIdentifier("closeHow")
                    }
                    .padding(20)
                    .padding(.top, 12)
                }
                .background(HowTo.ground)
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private var text: String {
        guard step == .connect else { return t("welcome.\(name).text") }
        guard model.settings.mode.hasVPN else { return t("welcome.connect.loopback") }
        // Said before iOS asks, so that the question doesn't come out of nowhere.
        let asks = model.usesLocation && model.whereabouts == .unasked
        return t("welcome.connect.text") + (asks ? " " + t("welcome.connect.location") : "")
    }

    private var name: String {
        switch step {
        case .bring: "bring"
        case .allow: "allow"
        case .connect: "connect"
        }
    }

    /// One shape through all steps. It ends as the connect button.
    @ViewBuilder private func picture(_ area: CGSize) -> some View {
        let size = min(area.width * 0.52, area.height * 0.28, 240)
        if step == .connect {
            ConnectButton().frame(width: size, height: size).transition(.opacity)
        } else {
            MorphShape(square: 0, wave: step == .bring ? 0.06 : 0.03, turn: step == .bring ? 0 : 0.5 / 9)
                .fill(palette[step == .bring ? .primaryContainer : .tertiaryContainer])
                .frame(width: size, height: size)
                .overlay {
                    Image(systemName: step == .bring ? "tray.and.arrow.down.fill" : "checkmark.shield.fill")
                        .font(.system(size: size * 0.3, weight: .semibold))
                        .foregroundStyle(palette[step == .bring ? .onPrimaryContainer : .onTertiaryContainer])
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityHidden(true)
                .transition(.opacity)
        }
    }

    @ViewBuilder private var buttons: some View {
        VStack(spacing: 10) {
            switch step {
            case .bring:
                ImportButton(words: t("import.choose"))
                Button(t("welcome.how")) { isShowingHow = true }.buttonStyle(MaterialButton(kind: .tonal, isWide: true)).accessibilityIdentifier("how")
                Button(t("welcome.loopback")) { model.change { $0.mode = .loopbackOnly } }.buttonStyle(MaterialButton(kind: .text, isWide: true)).accessibilityIdentifier("justLoopback")
            case .allow:
                Button(t("welcome.allow.button")) { Task { await model.allow() } }.buttonStyle(MaterialButton(isWide: true)).accessibilityIdentifier("allow")
            case .connect:
                Button(t("welcome.later")) { withAnimation(Motion.slow) { model.hasStarted = true } }.buttonStyle(MaterialButton(kind: .text, isWide: true)).accessibilityIdentifier("later")
            }
        }
        .frame(minHeight: 188, alignment: .bottom)
    }

    private var steps: some View {
        HStack(spacing: 8) {
            ForEach(Step.allCases, id: \.self) { one in
                Capsule().fill(one == step ? palette[.primary] : palette[.outlineVariant]).frame(width: one == step ? 28 : 8, height: 8)
            }
        }
        .frame(minHeight: 44)
        // The title says it.
        .accessibilityHidden(true)
    }
}

/// Opens the file picker. The same in the first launch and in Settings.
struct ImportButton: View {
    var words: String
    @Environment(AppModel.self) private var model
    @State private var isPicking = false

    var body: some View {
        Button {
            #if targetEnvironment(simulator)
                model.addDemo()
            #else
                isPicking = true
            #endif
        } label: { Label(words, systemImage: "folder.fill") }
            .buttonStyle(MaterialButton(isWide: true))
            .accessibilityIdentifier("import")
            .fullScreenCover(isPresented: $isPicking) {
                FilePicker { urls in
                    isPicking = false
                    // Closing the picker is no mistake, so nothing is said then.
                    if !urls.isEmpty { Task { await model.add(urls) } }
                }
                .ignoresSafeArea()
            }
    }
}

/// Apple's picker, asked for a copy. SwiftUI's `fileImporter` opens the file where it lies, and
/// apps that were signed again often have no right to that: the picker closes and nothing comes.
/// The copy lies in the app's own folder and is deleted once it was read.
private struct FilePicker: UIViewControllerRepresentable {
    var done: ([URL]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // Everything can be tapped: iOS doesn't know `.conf` on every phone and would grey it
        // out. The app says itself when a file is the wrong one.
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let done: ([URL]) -> Void

        init(done: @escaping ([URL]) -> Void) { self.done = done }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { done(urls) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { done([]) }
    }
}

/// How to get the zip from a VPN provider.
struct HowTo: View {
    @Environment(\.palette) private var palette

    static var ground: some View { Ground() }

    private struct Ground: View {
        @Environment(\.palette) private var palette
        var body: some View { palette[.surface].ignoresSafeArea() }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Heading(words: t("how.title"))
            ForEach(1...4, id: \.self) { number in
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text("\(number)").font(.title2).foregroundStyle(palette[.primary]).frame(minWidth: 18)
                    Text(t("how.\(number)")).lineSpacing(3).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(18)
                .card(number - 1, of: 4)
            }
            Text(t("how.note")).font(.label1).foregroundStyle(palette[.onSurfaceVariant]).lineSpacing(3).padding(8).padding(.top, 4)
        }
    }
}
