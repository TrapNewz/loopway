import SwiftUI

/// Explains what went wrong and what helps, in words instead of codes.
struct TroubleScreen: View {
    var trouble: Trouble
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette

    var body: some View {
        GeometryReader { area in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 32)
                    MorphShape(square: 0, wave: 0.07, scallops: 7)
                        .fill(palette[.errorContainer])
                        .frame(width: 148, height: 148)
                        .overlay { Image(systemName: icon).font(.system(size: 52, weight: .semibold)).foregroundStyle(palette[.onErrorContainer]) }
                        .accessibilityHidden(true)
                    VStack(spacing: 14) {
                        Text(t("trouble.\(name).title")).font(.headline1).accessibilityAddTraits(.isHeader).accessibilityIdentifier("trouble")
                        Text(t("trouble.\(name).text")).foregroundStyle(palette[.onSurfaceVariant]).lineSpacing(4)
                    }
                    .multilineTextAlignment(.center)
                    .padding(.top, 32)
                    if let words, !words.isEmpty {
                        Text(words).font(.label1).frame(maxWidth: .infinity, alignment: .leading).padding(18).card().padding(.top, 20).textSelection(.enabled)
                    }
                    Spacer(minLength: 32)
                    Button(t("trouble.close")) { model.trouble = nil }.buttonStyle(MaterialButton(isWide: true)).accessibilityIdentifier("closeTrouble")
                }
                .frame(maxWidth: 480)
                .padding(28)
                .frame(maxWidth: .infinity, minHeight: area.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { palette[.surface].ignoresSafeArea() }
        .sensoryFeedback(.error, trigger: trouble, condition: { _, _ in true })
    }

    /// What iOS said, word for word.
    private var words: String? {
        switch trouble {
        case .other(let words), .notStarted(let words): words
        default: nil
        }
    }

    private var name: String {
        switch trouble {
        case .notStarted: "start"
        case .silent: "silent"
        case .nobody: "nobody"
        case .noEntitlement: "entitlement"
        case .noExtension: "extension"
        case .notAllowed: "denied"
        case .noKeychain: "keychain"
        case .other: "other"
        }
    }

    private var icon: String {
        switch trouble {
        case .notStarted: "bolt.slash.fill"
        case .silent: "ellipsis"
        case .nobody: "server.rack"
        case .noEntitlement: "signature"
        case .noExtension: "puzzlepiece.extension.fill"
        case .notAllowed: "hand.raised.fill"
        case .noKeychain: "key.slash.fill"
        case .other: "exclamationmark"
        }
    }
}
