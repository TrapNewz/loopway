import LoopwayCore
import SwiftUI

/// The screen below, with the colors that a sheet doesn't get by itself.
struct LoginSheet: View {
    var question: AppModel.LoginQuestion
    @Environment(AppModel.self) private var model

    var body: some View {
        Themed(look: model.look) { LoginScreen(question: question) }.environment(model).presentationDragIndicator(.visible)
    }
}

/// Asks for what an OpenVPN server wants to know besides the file: a user name and a password, the
/// password of a locked key, or both.
struct LoginScreen: View {
    var question: AppModel.LoginQuestion
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var user = ""
    @State private var password = ""
    @State private var keyPassword = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                Text(t("login.title")).font(.headline1).accessibilityAddTraits(.isHeader).accessibilityIdentifier("login")
                Text(question.file ?? t("files.earlier")).font(.title2).foregroundStyle(palette[.onSurfaceVariant]).lineLimit(2).truncationMode(.middle)
                if question.isRefused { FieldProblem(t("login.refused")) }
                VStack(alignment: .leading, spacing: 9) {
                    if question.wantsLogin {
                        Field(prompt: t("login.user"), text: $user, keyboard: .asciiCapable, isWrong: question.isRefused) {}
                            .textContentType(.username)
                            .accessibilityIdentifier("login.user")
                        Field(prompt: t("login.password"), text: $password, keyboard: .asciiCapable, isSecret: true, isWrong: question.isRefused, submit: save)
                            .textContentType(.password)
                            .accessibilityIdentifier("login.password")
                        Note(t("login.where"))
                    }
                    if question.wantsKeyPassword {
                        Field(prompt: t("login.key"), text: $keyPassword, keyboard: .asciiCapable, isSecret: true, submit: save)
                            .accessibilityIdentifier("login.key")
                        Note(t("login.key.where"))
                    }
                }
                .privacySensitive()
                .padding(.top, 9)
                Button(t(question.connects ? "login.connect" : "login.save"), action: save)
                    .buttonStyle(MaterialButton(isWide: true))
                    .disabled(!isComplete)
                    .accessibilityIdentifier("login.save")
                    .padding(.top, 9)
                Button(t("login.later")) { dismiss() }
                    .buttonStyle(MaterialButton(kind: .text, isWide: true))
                    .accessibilityIdentifier("login.later")
                Note(t("login.note"))
            }
            .frame(maxWidth: 480)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .background { palette[.surface].ignoresSafeArea() }
        // A password isn't shown again, but the name helps to see what is there.
        .onAppear { user = question.user }
    }

    private var isComplete: Bool {
        (!question.wantsLogin || !name.isEmpty && !password.isEmpty) && (!question.wantsKeyPassword || !keyPassword.isEmpty)
    }

    /// A copied name often has a space at its end. A password may be meant that way.
    private var name: String { user.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        guard isComplete else { return }
        let typed = OpenVPN.Login(user: name, password: password, keyPassword: keyPassword)
        // First, or what goes wrong with saving would have nowhere to be shown.
        dismiss()
        model.answer(question, with: typed)
    }
}
