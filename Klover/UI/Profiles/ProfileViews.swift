import PhotosUI
import SwiftUI

// A profile's look: its tone, its shape, and its photo or initial.
struct ProfileAvatar: View {
    @Environment(AppModel.self) private var app
    @Environment(\.activeEvent) private var event
    let profile: SavedProfile
    var size: CGFloat = 36

    var body: some View {
        let tone = profileTone(profile.tone)
        ZStack {
            if let photo = app.profiles.photo(profile) {
                Image(uiImage: photo).resizable().scaledToFill().frame(width: size, height: size).clipShape(ProfileShapeView(index: profile.shape))
            } else {
                ProfileShapeView(index: profile.shape).fill(tone.gradient).frame(width: size, height: size)
                Text(profile.initial).font(.system(size: size * 0.46, weight: .bold, design: .rounded)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .eventRing(profile, event: event, size: size)
        .accessibilityLabel(profile.displayName)
    }
}

func profileTone(_ i: Int) -> Color {
    Color(hue: Double(i % profileTones) / Double(profileTones), saturation: 0.55, brightness: 0.78)
}

// twenty outlines: a circle, a rounded square, and scalloped ones with more or fewer petals
struct ProfileShapeView: Shape {
    let index: Int

    func path(in rect: CGRect) -> Path {
        let i = index % profileShapes
        if i == 0 { return Circle().path(in: rect) }
        if i == 1 { return RoundedRectangle(cornerRadius: rect.width * 0.32, style: .continuous).path(in: rect) }
        let petals = 4 + (i - 2) % 9              // 4...12
        let depth = i < 11 ? 0.07 : 0.13
        var p = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        for step in 0...240 {
            let t = Double(step) / 240 * 2 * .pi
            let rr = r * (1 - depth + depth * cos(Double(petals) * t))
            let pt = CGPoint(x: c.x + CGFloat(cos(t) * rr), y: c.y + CGFloat(sin(t) * rr))
            if step == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

// the toolbar button that shows who is signed in
struct ProfileButton: View {
    @Environment(AppModel.self) private var app
    @State private var showPicker = false

    var body: some View {
        if let profile = app.profiles.active {
            Button { showPicker = true } label: { ProfileAvatar(profile: profile, size: 28) }
                .accessibilityLabel("Profiles")
                .sheet(isPresented: $showPicker) { ProfilePicker() }
        }
    }
}

struct ProfilePicker: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var editing: SavedProfile?
    @State private var adding = false
    @State private var removing: SavedProfile?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(app.profiles.profiles.sorted { $0.addedAt < $1.addedAt }) { profile in
                        Button { select(profile) } label: {
                            HStack(spacing: 14) {
                                ProfileAvatar(profile: profile, size: 46)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(profile.displayName).font(.headline).foregroundStyle(.primary)
                                    Text(host(profile.serverUrl)).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                if profile.key == app.profiles.activeKey { Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold) }
                            }
                        }
                        .swipeActions {
                            Button("Remove", role: .destructive) { removing = profile }
                            Button("Edit") { editing = profile }.tint(.accentColor)
                        }
                        .contextMenu {
                            Button("Edit", systemImage: "pencil") { editing = profile }
                            Button("Remove", systemImage: "trash", role: .destructive) { removing = profile }
                        }
                    }
                } footer: { Text("Each profile keeps its own history, stats, downloads and settings on this device.") }
                if app.profiles.profiles.count < maxProfiles {
                    Section { Button("Add Profile", systemImage: "plus.circle.fill") { adding = true } }
                }
            }
            .navigationTitle("Profiles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { ConfirmButton { dismiss() } } }
            .sheet(item: $editing) { ProfileEditor(profile: $0) }
            .sheet(isPresented: $adding, onDismiss: { dismiss() }) { LoginView(adding: true) }
            .confirmationDialog(removing.map { String(localized: "Remove \($0.displayName)?") } ?? "", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                Button("Remove", role: .destructive) { if let r = removing { Task { await app.removeProfile(r.key) } } }
            } message: { Text("Its history, stats and downloads on this device are removed too.") }
            .alert("This profile couldn't sign in", isPresented: $failed) { Button("OK") {} } message: { Text("Its login ended. Add it again.") }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color(.systemGroupedBackground))
    }

    private func select(_ profile: SavedProfile) {
        guard profile.key != app.profiles.activeKey else { dismiss(); return }
        Task {
            if await app.switchTo(profile.key) { dismiss() } else { failed = true }
        }
    }

    private func host(_ url: String) -> String { URL(string: url)?.host ?? url }
}

struct ProfileEditor: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let profile: SavedProfile
    @State private var name = ""
    @State private var tone = 0
    @State private var shape = 0
    @State private var photoItem: PhotosPickerItem?

    var body: some View {
        let live = app.profiles.profile(profile.key) ?? profile
        NavigationStack {
            Form {
                Section {
                    HStack { Spacer(); ProfileAvatar(profile: preview(live), size: 96); Spacer() }
                        .listRowBackground(Color.clear)
                }
                Section("Name") { TextField(live.username, text: $name) }
                Section("Colour") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 10) {
                        ForEach(0..<profileTones, id: \.self) { i in
                            Button { tone = i } label: {
                                Circle().fill(profileTone(i)).frame(width: 30, height: 30)
                                    .overlay { if tone == i { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Section("Shape") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                        ForEach(0..<profileShapes, id: \.self) { i in
                            Button { shape = i } label: {
                                ProfileShapeView(index: i).fill(shape == i ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary)).frame(width: 40, height: 40)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if let event = SeasonalEvents.active(.now), app.settings.v.seasonalEvents {
                    Section { Toggle(isOn: Binding(get: { live.seasonal == event.id }, set: { on in app.profiles.update(profile.key) { $0.seasonal = on ? event.id : nil } })) { Text("Wear the \(event.event.name) border") } }
                }
                Section {
                    PhotosPicker(selection: $photoItem, matching: .images) { Label("Choose a Photo", systemImage: "photo") }
                    if live.photo != nil { Button("Remove Photo", role: .destructive) { app.profiles.setPhoto(profile.key, jpeg: nil) } }
                }
            }
            .navigationTitle("Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { name = live.name; tone = live.tone; shape = live.shape }
            .onChange(of: photoItem) { _, item in
                Task {
                    guard let data = try? await item?.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
                    let side: CGFloat = 400
                    let scale = min(side / max(image.size.width, image.size.height), 1)
                    let out = UIGraphicsImageRenderer(size: CGSize(width: image.size.width * scale, height: image.size.height * scale)).image { _ in
                        image.draw(in: CGRect(origin: .zero, size: CGSize(width: image.size.width * scale, height: image.size.height * scale)))
                    }
                    app.profiles.setPhoto(profile.key, jpeg: out.jpegData(compressionQuality: 0.85))
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton("Save") {
                        app.profiles.update(profile.key) { $0.name = name; $0.tone = tone; $0.shape = shape }
                        dismiss()
                    }
                }
            }
        }
    }

    private func preview(_ p: SavedProfile) -> SavedProfile { var q = p; q.name = name; q.tone = tone; q.shape = shape; return q }
}
