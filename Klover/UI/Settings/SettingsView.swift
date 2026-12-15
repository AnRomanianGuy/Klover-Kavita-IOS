import SwiftUI

// Three tabs, as on Android: Account, Appearance and Reader, each a grouped list.
struct SettingsView: View {
    enum Page: String, CaseIterable, Identifiable {
        case account = "Account", appearance = "Appearance", reader = "Reader"
        var id: String { rawValue }
    }

    @State private var page = Page.account

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Settings", selection: $page) {
                        ForEach(Page.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                switch page {
                case .account: AccountSettings()
                case .appearance: AppearanceSettings()
                case .reader: ReaderSettings()
                }
            }
            .tabBarScroll()
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { AboutView() } label: { Label("About", systemImage: "info.circle") }
                }
            }
        }
    }
}

// A symbol on a coloured rounded square, the way the Settings app draws its rows.
struct SettingsLabel: View {
    let title: LocalizedStringKey
    let symbol: String
    var color: Color = .accentColor

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 29, height: 29)
                .background(color.gradient, in: .rect(cornerRadius: 7, style: .continuous))
        }
    }
}
