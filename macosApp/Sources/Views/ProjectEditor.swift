// SPDX-License-Identifier: GPL-3.0-or-later
import GoodtimeKit
import SwiftUI

extension MacProject {
    // Indexes are persisted in the shared label table and Mac archives.
    static let palette: [(name: String, color: Color)] = [
        ("Red", .red), ("Orange", .orange), ("Yellow", .yellow), ("Green", .green),
        ("Mint", .mint), ("Teal", .teal), ("Cyan", .cyan), ("Blue", .blue),
        ("Indigo", .indigo), ("Purple", .purple), ("Pink", .pink), ("Brown", .brown)
    ]

    var tint: Color {
        Self.palette.indices.contains(Int(colorIndex)) ? Self.palette[Int(colorIndex)].color : .secondary
    }
}

extension MacProfile {
    // Spelled-out minutes for menus and labels; the compact form stays "25/5".
    var minutesTitle: String {
        let focus = "Focus \(Int(focus)) min"
        guard interval > 0, longRest > 0 else { return "\(focus) · Rest \(Int(rest)) min" }
        return "\(focus) · Rest \(Int(rest)) min · Long rest \(Int(longRest)) min every \(Int(interval)) sessions"
    }
}

struct ProjectEditor: View {
    @ObservedObject var model: TimerModel
    let original: MacProject?
    let select: Bool
    @Environment(\.dismiss) private var dismiss
    @FocusState private var editingName: Bool
    @State private var name: String
    @State private var color: Int32
    @State private var favorite: Bool
    @State private var saving = false
    @State private var error: String?

    init(model: TimerModel, original: MacProject? = nil, select: Bool = false) {
        self.model = model
        self.original = original
        self.select = select
        let labels = model.library?.labels ?? []
        let used = Set(labels.map { Int($0.colorIndex) })
        let suggested = MacProject.palette.indices.first { !used.contains($0) } ?? labels.count % MacProject.palette.count
        _color = State(initialValue: original?.colorIndex ?? Int32(suggested))
        _name = State(initialValue: original?.name ?? "")
        _favorite = State(initialValue: original?.favorite ?? false)
    }

    private var trimmed: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
    }

    private var validation: String? {
        if trimmed.utf16.count > 32 || trimmed.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) {
            return "Use up to 32 characters on one line."
        }
        if ["No project", "All projects", "PRODUCTIVITY_DEFAULT_LABEL", "PRODUCTIVITY_OTHERS_LABEL"].contains(trimmed) {
            return "This name is reserved."
        }
        if model.library?.labels.contains(where: { $0.name == trimmed && $0.name != original?.name }) == true {
            return "An active or archived project already has this name."
        }
        return nil
    }

    private var project: MacProject {
        MacProject(name: trimmed, colorIndex: color, favorite: favorite, archived: original?.archived ?? false)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(original == nil ? "New Project" : "Edit Project").font(.title2.bold())
            HStack {
                TextField("Project name", text: $name).focused($editingName)
                    .textFieldStyle(.roundedBorder).controlSize(.large)
                Button {
                    editingName = true
                    NSApp.orderFrontCharacterPalette(nil)
                } label: { Image(systemName: "face.smiling") }
                .help("Insert emoji in the project name")
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Label color").font(.headline)
                HStack(spacing: 7) {
                    ForEach(MacProject.palette.indices, id: \.self) { index in
                        let swatch = MacProject.palette[index]
                        Button { color = Int32(index) } label: {
                            Circle().fill(swatch.color).frame(width: 23, height: 23)
                                .overlay {
                                    if color == Int32(index) {
                                        Image(systemName: "checkmark").font(.caption.bold())
                                            .foregroundStyle(.white).shadow(radius: 2)
                                    }
                                }
                        }
                        .buttonStyle(.plain).help(swatch.name).accessibilityLabel(swatch.name)
                        .accessibilityAddTraits(color == Int32(index) ? .isSelected : [])
                    }
                }
            }
            HStack {
                Image(nsImage: ProjectDot.image(project.tint, selected: false))
                Text(trimmed.isEmpty ? "Project name" : trimmed).lineLimit(1)
                Spacer()
                if favorite { Image(systemName: "star.fill").foregroundStyle(.orange) }
            }.font(.headline).padding(12).background(project.tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            Toggle("Pin to favorites in the timer menu", isOn: $favorite)
            if let message = validation ?? error { Text(message).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(original == nil ? "Create Project" : "Save Changes") {
                    saving = true
                    model.saveProject(project, original: original?.name, select: select) { failure in
                        saving = false
                        error = failure
                        if failure == nil { dismiss() }
                    }
                }.keyboardShortcut(.defaultAction).disabled(trimmed.isEmpty || validation != nil)
            }
        }
        .padding(24).frame(width: 416).disabled(saving).interactiveDismissDisabled(saving)
        .onAppear { editingName = true }
        .onChange(of: name) { _ in error = nil }
    }
}
