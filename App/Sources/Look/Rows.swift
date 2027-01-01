import SwiftUI

/// A sentence that explains something.
struct Note: View {
    var words: String
    @Environment(\.palette) private var palette

    init(_ words: String) { self.words = words }

    var body: some View {
        Text(words)
            .font(.label1)
            .foregroundStyle(palette[.onSurfaceVariant])
            .lineSpacing(3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
    }
}

struct SwitchRow: View {
    var title: String
    var text: String?
    var place = 0
    var count = 1
    @Binding var isOn: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title2)
                if let text { Text(text).font(.label1).foregroundStyle(palette[.onSurfaceVariant]).lineSpacing(2) }
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 4)
        }
        .toggleStyle(MaterialSwitch())
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(minHeight: 64)
        .card(place, of: count)
    }
}

/// One of several, with a round mark.
struct ChoiceCard: View {
    var title: String
    var text: String?
    var isOn: Bool
    var place: Int
    var count: Int
    var action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: isOn ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(isOn ? palette.mark : palette[.outline])
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.title2)
                    if let text { Text(text).font(.label1).foregroundStyle(isOn ? palette[.onSecondaryContainer] : palette[.onSurfaceVariant]).lineSpacing(2) }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(isOn ? palette[.onSecondaryContainer] : palette[.onSurface])
            .padding(18)
            .card(place, of: count, tone: isOn ? .secondaryContainer : .surfaceContainer)
        }
        .buttonStyle(Soft(scale: 0.985))
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct Field: View {
    var prompt: String
    /// For VoiceOver, if the prompt is only an example.
    var label: String?
    @Binding var text: String
    var keyboard = UIKeyboardType.default
    /// Shows dots, for a key.
    var isSecret = false
    var isWrong = false
    var capitals = TextInputAutocapitalization.never
    var submit: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        input
            .keyboardType(keyboard)
            .autocorrectionDisabled()
            .textInputAutocapitalization(capitals)
            .submitLabel(.done)
            .onSubmit(submit)
            .accessibilityLabel(label ?? prompt)
            .padding(.horizontal, 18)
            .frame(minHeight: 56)
            .background(palette[.surfaceHigh], in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(isWrong ? palette[.error] : .clear, lineWidth: 2) }
    }

    @ViewBuilder private var input: some View {
        let hint: Text = Text(prompt).foregroundStyle(palette[.onSurfaceVariant])
        if isSecret { SecureField("", text: $text, prompt: hint) } else { TextField("", text: $text, prompt: hint) }
    }
}

/// What is wrong with what was typed, below its field.
struct FieldProblem: View {
    var words: String
    @Environment(\.palette) private var palette

    init(_ words: String) { self.words = words }

    var body: some View {
        // The words stay in the usual ink: red ones are harder to read on a card.
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(palette[.error]).accessibilityHidden(true)
            Text(words)
        }
        .font(.label1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .transition(.opacity)
    }
}

/// How something is right now, with room for a button beside it.
struct StateCard<Trailing: View>: View {
    var icon: String
    var isGood = false
    var title: String
    var text: String?
    @ViewBuilder var trailing: Trailing
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 14) {
                Badge(icon: icon, isStrong: isGood)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title2).foregroundStyle(palette[.onSurface])
                    if let text { Text(text).font(.label1).foregroundStyle(palette[.onSurfaceVariant]) }
                }
                .contentTransition(.opacity)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            trailing
        }
        .padding(14)
        .frame(minHeight: 76)
        .card()
    }
}

/// Looks again. Turns while it does.
struct RefreshButton: View {
    var words: String
    var isTurning: Bool
    var paper = Tone.surfaceHigh
    var action: @MainActor () async -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button {
            guard !isTurning else { return }
            Task { await action() }
        } label: {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(palette[.onSurfaceVariant])
                .symbolEffect(.rotate, options: .repeat(.continuous), isActive: isTurning && !Motion.isReduced)
                .frame(width: 44, height: 44)
                .background(palette[paper], in: Circle())
        }
        .buttonStyle(Soft(scale: 0.88))
        .sensoryFeedback(.impact(weight: .light), trigger: isTurning) { _, new in new }
        .accessibilityLabel(words)
        .accessibilityValue(isTurning ? t("refreshing") : "")
    }
}

/// The second look before something goes. While it goes, nothing can be tapped twice.
struct Question: View {
    var words: String
    var yes: String
    var cancel: () -> Void
    var action: @MainActor () async -> Void
    @State private var isWorking = false
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 10) {
            Text(words).lineSpacing(3).frame(maxWidth: .infinity, alignment: .leading).padding(8)
            Button {
                guard !isWorking else { return }
                isWorking = true
                Task {
                    await action()
                    isWorking = false
                }
            } label: {
                Text(yes).opacity(isWorking ? 0 : 1).overlay { if isWorking { ProgressView().tint(palette[.onErrorContainer]) } }
            }
            .buttonStyle(MaterialButton(kind: .danger, isWide: true))
            Button(t("cancel"), action: cancel).buttonStyle(MaterialButton(kind: .text, isWide: true)).disabled(isWorking)
        }
    }
}

/// A button for something that can't be undone. It asks once more in its own place.
struct AskedTwice: View {
    var words: String
    var question: String
    var yes: String
    var action: @MainActor () async -> Void
    @State private var isAsking = false

    var body: some View {
        if isAsking {
            Question(words: question, yes: yes, cancel: { ask(false) }, action: action)
                .padding(12)
                .card()
                .transition(.opacity)
        } else {
            Button(words) { ask(true) }.buttonStyle(MaterialButton(kind: .danger, isWide: true))
        }
    }

    private func ask(_ isAsking: Bool) { withAnimation(Motion.spatial) { self.isAsking = isAsking } }
}
