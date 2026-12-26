import GymCore
import PhotosUI
import SwiftUI

/// The owner's name and photo: a setting and one file in the App Group. On this iPhone only, not in backups.
enum ProfileIdentity {
    static let nameKey = "profileName"
    static let photoKey = "profilePhotoFile"

    static var photoDirectory: URL { MediaLibrary.photosDirectory.deletingLastPathComponent().appending(path: "ProfilePhoto") }

    static func image(_ fileName: String) -> UIImage? {
        fileName.isEmpty ? nil : UIImage(contentsOfFile: photoDirectory.appending(path: fileName).path)
    }
}

/// Round photo; without one the first letter of the name, or a person.
struct ProfileAvatar: View {
    let name: String
    let image: UIImage?
    var size: CGFloat = 72

    var body: some View {
        ZStack {
            Circle().fill(Theme.field)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let first = name.first {
                Text(String(first).uppercased()).font(.system(size: size * 0.39, weight: .semibold))
            } else {
                Image(systemName: "person.fill").font(.system(size: size * 0.39, weight: .semibold))
            }
        }
        .foregroundStyle(Theme.text)
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

/// Top of Settings: photo, name, "1,349 workouts · since Mar 2019", Edit Profile.
struct ProfileCard: View {
    /// nil until counted, or with no workouts.
    let caption: String?
    @AppStorage(ProfileIdentity.nameKey, store: GymStore.sharedDefaults) private var name = ""
    @AppStorage(ProfileIdentity.photoKey, store: GymStore.sharedDefaults) private var photo = ""
    @State private var image: UIImage?
    @State private var editing = false

    var body: some View {
        VStack(spacing: 0) {
            ProfileAvatar(name: name, image: image)
            Text(name.isEmpty ? "Your profile" : name)
                .appFont(22, .bold).tracking(-0.3)
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
                .padding(.top, 12)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("profileName")
            // The space is kept while counting, so the card does not jump.
            Text(caption ?? " ").captionText().multilineTextAlignment(.center).padding(.top, 4)
            Button("Edit Profile") { editing = true }
                .buttonStyle(.primary(.tint))
                .padding(.top, 16)
                .accessibilityIdentifier("editProfile")
        }
        .frame(maxWidth: .infinity)
        .cardStyle(padding: 20)
        .onChange(of: photo, initial: true) { image = ProfileIdentity.image(photo) }
        .sheet(isPresented: $editing) { EditProfileSheet() }
    }
}

/// Name and photo. Nothing changes until Save.
struct EditProfileSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ProfileIdentity.nameKey, store: GymStore.sharedDefaults) private var savedName = ""
    @AppStorage(ProfileIdentity.photoKey, store: GymStore.sharedDefaults) private var savedPhoto = ""
    @State private var name = ""
    @State private var image: UIImage?
    /// A newly picked photo, not saved yet.
    @State private var newPhoto: Data?
    @State private var photoChanged = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var error: String?
    @State private var saving = false

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var changed: Bool { photoChanged || trimmedName != savedName }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ProfileAvatar(name: trimmedName, image: image, size: 96)
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Text(image == nil ? "Add Photo" : "Change Photo")
                    }
                    .buttonStyle(.primary(.tint, fullWidth: false))
                    .padding(.top, 16)
                    .accessibilityIdentifier("profilePhoto")
                    if image != nil {
                        Button("Remove Photo", role: .destructive) {
                            image = nil
                            newPhoto = nil
                            pickerItem = nil
                            photoChanged = true
                        }
                        .buttonStyle(.primary(.plainDanger, fullWidth: false))
                        .padding(.top, 4)
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .appFont(15).foregroundStyle(Theme.danger).padding(.top, 12)
                    }
                    VStack(alignment: .leading, spacing: Metric.labelGap) {
                        GroupLabel("Name")
                        TextField("Your name", text: $name)
                            .appFont(17)
                            .textContentType(.name)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .frame(minHeight: 28)
                            .insetField(padding: 12)
                            .accessibilityLabel("Name")
                            .accessibilityIdentifier("profileNameField")
                    }
                    .padding(.top, 24)
                }
                .padding(Theme.margin)
            }
            .background(Theme.bg)
            .navigationTitle("Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }.disabled(!changed || saving).accessibilityIdentifier("saveProfile")
                }
            }
        }
        .presentationBackground(Theme.bg)
        .interactiveDismissDisabled(changed)
        .onAppear {
            name = savedName
            image = ProfileIdentity.image(savedPhoto)
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self), let picked = UIImage(data: data) else {
                    error = "That image couldn't be opened."
                    return
                }
                error = nil
                image = picked
                newPhoto = data
                photoChanged = true
            }
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        if photoChanged {
            let dir = ProfileIdentity.photoDirectory, old = savedPhoto
            var file = ""
            if let newPhoto {
                do {
                    file = try await Task.detached { try ExercisePhotoFiles.save(newPhoto, in: dir) }.value
                } catch {
                    self.error = "That image couldn't be saved."
                    return
                }
            }
            savedPhoto = file
            if !old.isEmpty { ExercisePhotoFiles.remove(old, in: dir) }
        }
        savedName = trimmedName
        dismiss()
    }
}
