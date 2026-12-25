import SwiftUI

struct OnboardingView: View {
    var done: () -> Void
    @EnvironmentObject private var app: AppCoordinator
    @EnvironmentObject private var prefs: PreferencesStore
    @EnvironmentObject private var permissions: PermissionManager

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SnowPreview(density: 1, wind: 0.4, active: true).frame(height: 130)
                .overlay(alignment: .bottomLeading) {
                    Text("Welcome to SnowDesk").font(.largeTitle.weight(.semibold)).foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.5), radius: 4, y: 1).padding(20).padding(.bottom, 14)
                }
            VStack(alignment: .leading, spacing: 14) {
                item("snowflake", "Snow falls over your work", "It settles on windows and at the bottom of the screen. Clicks and typing pass straight through.")
                item("menubar.arrow.up.rectangle", "Everything is in the menu bar", "Click the snowflake for weather, cleaning tools and settings.")
                item("wind", "Clean up by hand", "Press ⌃⌥T for the tools. Esc or a right-click always puts the tool away.")
                Divider()
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: permissions.accessibility ? "checkmark.circle.fill" : "accessibility").font(.title2)
                        .foregroundStyle(permissions.accessibility ? .green : .accentColor).frame(width: 30)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Accessibility access (optional)").font(.headline)
                        Text("Lets snow react the moment a window moves, and settle on the Dock. SnowDesk works without it, never reads window contents or typing, and sends nothing over the network.")
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        if !permissions.accessibility { Button("Allow Accessibility…") { permissions.requestAccessibility() }.padding(.top, 2) }
                    }
                }
            }
            .padding(.horizontal, 24)
            HStack {
                Toggle("Open at login", isOn: $prefs.settings.general.launchAtLogin)
                Spacer()
                Button("Let It Snow", action: done).keyboardShortcut(.defaultAction).controlSize(.large)
            }
            .padding(.horizontal, 24).padding(.bottom, 20)
        }
        .frame(width: 520)
        .ignoresSafeArea()
    }

    private func item(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Color.accentColor).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
