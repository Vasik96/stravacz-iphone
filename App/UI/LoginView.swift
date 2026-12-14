import SwiftUI

struct LoginView: View {
    @Environment(AppModel.self) private var model
    @State private var passwordVisible = false
    @FocusState private var focus: Field?

    private enum Field { case username, password, canteen }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 14) {
                        Image(systemName: "fork.knife")
                            .font(.system(size: 40, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 92, height: 92)
                            .glassEffect(.regular.tint(.accentColor), in: .rect(cornerRadius: 26))
                        Text(L("slogan"))
                            .font(.largeTitle.bold())
                            .multilineTextAlignment(.center)
                        Text(L("login_subtitle"))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }

                Section {
                    TextField(L("username"), text: $model.username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .username)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                        .accessibilityIdentifier("username")
                    HStack {
                        Group {
                            if passwordVisible {
                                TextField(L("password"), text: $model.password)
                            } else {
                                SecureField(L("password"), text: $model.password)
                            }
                        }
                        .textContentType(.password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .password)
                        .submitLabel(.next)
                        .onSubmit { focus = .canteen }
                        .accessibilityIdentifier("password")
                        Button(L(passwordVisible ? "hide" : "show"), systemImage: passwordVisible ? "eye.slash" : "eye") {
                            passwordVisible.toggle()
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                    }
                    TextField(L("canteen_number"), text: $model.canteen)
                        .keyboardType(.numberPad)
                        .focused($focus, equals: .canteen)
                        .accessibilityIdentifier("canteen")
                }

                Section {
                    Toggle(L("remember_login"), isOn: $model.rememberLogin)
                } footer: {
                    Text(L("remember_login_body"))
                }

                if let error = model.error {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaBar(edge: .bottom) {
                Button {
                    focus = nil
                    Task { await model.login() }
                } label: {
                    Group {
                        if model.loading { ProgressView() } else { Text(L("sign_in")).fontWeight(.semibold) }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(model.loading)
                .accessibilityIdentifier("sign-in")
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
        }
    }
}
