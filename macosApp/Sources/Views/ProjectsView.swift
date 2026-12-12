// SPDX-License-Identifier: GPL-3.0-or-later
import GoodtimeKit
import SwiftUI

struct ProjectsView: View {
    @ObservedObject var model: TimerModel
    @State private var archived = false
    @State private var search = ""
    private enum Sheet: Identifiable {
        case edit(MacProject?)
        case remove(MacProject)

        var id: String {
            switch self {
            case .edit(let project): return "edit:" + (project?.name ?? "")
            case .remove(let project): return "remove:" + project.name
            }
        }
    }
    private enum DropSpot: Equatable {
        case row(String)
        case atEnd
    }
    @State private var sheet: Sheet?
    @State private var error: String?
    @State private var busy = false
    @State private var totals: [String: Int] = [:]
    @State private var dragOver: DropSpot?

    private var labels: [MacProject] { model.library?.labels ?? [] }
    private var visible: [MacProject] {
        labels.filter { $0.archived == archived && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) }
    }

    var body: some View {
        let rows = visible
        let activeCount = labels.filter { !$0.archived }.count
        VStack(spacing: 0) {
            HStack {
                Picker("Projects", selection: $archived) {
                    Text("Active (\(activeCount))").tag(false)
                    Text("Archived (\(labels.count - activeCount))").tag(true)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                Button {
                    archived = false
                    search = ""
                    sheet = .edit(nil)
                } label: { Label("New Project", systemImage: "plus") }
                .buttonStyle(.borderedProminent).disabled(model.library == nil)
            }.padding(18)
            Divider()
            if model.library == nil {
                Text(model.failure ?? "Loading projects…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if rows.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: search.isEmpty ? "tag" : "magnifyingglass").font(.largeTitle)
                    Text(!search.isEmpty ? "No matching projects" : archived ? "No archived projects" : "No projects yet")
                        .font(.headline)
                    if search.isEmpty && !archived { Text("Create a project to organize your focus sessions.") }
                }.foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(rows, id: \.name) { project in
                        row(project)
                    }
                    dropToEnd
                }.listStyle(.inset)
            }
            Divider()
            HStack {
                Text(search.isEmpty ? "Drag to reorder" : "Clear search to reorder")
                Spacer()
                Text("\(rows.reduce(0) { $0 + totals[$1.name, default: 0] }.focusDuration) focused")
            }.font(.callout).foregroundStyle(.secondary).padding(14)
        }
        .frame(minWidth: 490, minHeight: 330)
        .disabled(busy)
        .searchable(text: $search, prompt: "Search projects")
        .task(id: model.library.map(ObjectIdentifier.init)) {
            var minutes: [String: Int] = [:]
            let now = Date()
            for entry in model.library?.sessions ?? [] where entry.focus && entry.date <= now {
                minutes[entry.project, default: 0] += Int(entry.minutes)
            }
            totals = minutes
        }
        .sheet(item: $sheet) { item in
            switch item {
            case .edit(let project): ProjectEditor(model: model, original: project)
            case .remove(let project): RemoveProject(model: model, project: project)
            }
        }
        .alert("Couldn’t update projects", isPresented: Binding(get: { error != nil }, set: { _ in error = nil })) {
            Button("OK") {}
        } message: { Text(error ?? "") }
    }

    private func row(_ project: MacProject) -> some View {
        let selected = model.state?.project == project.name
        let locked = selected && model.state?.idle != true
        return HStack(spacing: 12) {
            handle(project)
            Image(nsImage: ProjectDot.image(project.tint, selected: false))
            Text(project.name).lineLimit(1)
            if selected {
                Image(systemName: locked ? "lock.fill" : "checkmark").foregroundStyle(.secondary)
                    .help(locked ? "Reset the timer to edit this project" : "Selected in timer")
            }
            Spacer()
            Text(totals[project.name, default: 0].focusDuration).monospacedDigit().foregroundStyle(.secondary)
            Button { update(project, favorite: !project.favorite) } label: {
                Image(systemName: project.favorite ? "star.fill" : "star")
                    .foregroundStyle(project.favorite ? Color.orange : .secondary)
            }.buttonStyle(.plain).disabled(locked)
                .help(project.favorite ? "Remove from favorites" : "Add to favorites")
            Menu { actions(project, locked: locked) } label: {
                Image(systemName: "ellipsis.circle")
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Project actions")
        }
        .padding(.vertical, 8).contentShape(Rectangle())
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(dragOver == DropSpot.row(project.name) ? Color.accentColor.opacity(0.18) : .clear))
        .dropDestination(for: ProjectDrag.self, action: { drops, _ in
            guard search.isEmpty, !busy, let dragged = drops.first?.name, dragged != project.name else { return false }
            reorder(dragged, before: project.name)
            return true
        }, isTargeted: { targeted in
            if targeted { dragOver = DropSpot.row(project.name) } else if dragOver == DropSpot.row(project.name) { dragOver = nil }
        })
        .contextMenu { actions(project, locked: locked) }
        .onTapGesture(count: 2) { if !locked { sheet = .edit(project) } }
    }

    /// Trailing drop zone so a project can be dragged to the end in one move.
    @ViewBuilder private var dropToEnd: some View {
        Color.clear
            .frame(height: 26)
            .contentShape(Rectangle())
            .listRowSeparator(.hidden)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(dragOver == DropSpot.atEnd ? Color.accentColor.opacity(0.18) : .clear))
            .dropDestination(for: ProjectDrag.self, action: { drops, _ in
                guard search.isEmpty, !busy, let dragged = drops.first?.name else { return false }
                reorder(dragged, before: nil)
                return true
            }, isTargeted: { targeted in
                if targeted { dragOver = DropSpot.atEnd } else if dragOver == DropSpot.atEnd { dragOver = nil }
            })
    }

    @ViewBuilder private func handle(_ project: MacProject) -> some View {
        let grip = Image(systemName: "line.3.horizontal")
            .foregroundStyle(.tertiary)
            .contentShape(Rectangle())
            .padding(.vertical, 4)
            .help(search.isEmpty ? "Drag to reorder" : "Clear search to reorder")
        if search.isEmpty {
            grip.draggable(ProjectDrag(name: project.name))
        } else {
            grip
        }
    }

    // A nil target moves the project to the end of the current section.
    private func reorder(_ dragged: String, before target: String?) {
        var order = visible.map(\.name).filter { $0 != dragged }
        if let target {
            guard let index = order.firstIndex(of: target) else { return }
            order.insert(dragged, at: index)
        } else {
            guard dragged != visible.last?.name else { return }
            order.append(dragged)
        }
        var names = labels.map(\.name)
        let positions = labels.indices.filter { labels[$0].archived == archived }
        for (index, name) in zip(positions, order) { names[index] = name }
        busy = true
        model.reorderProjects(names, completion: finish)
    }

    @ViewBuilder private func actions(_ project: MacProject, locked: Bool) -> some View {
        if !project.archived {
            Button("Use Project") { model.selectProject(project.name) }.disabled(model.state?.idle != true)
        }
        Group {
            Button("Edit Name and Color…") { sheet = .edit(project) }
            Button(project.favorite ? "Remove from Favorites" : "Add to Favorites") {
                update(project, favorite: !project.favorite)
            }
            Divider()
            Button(project.archived ? "Restore" : "Archive") { update(project, archived: !project.archived) }
            Button("Delete…", role: .destructive) { sheet = .remove(project) }
        }.disabled(locked)
    }

    private func update(_ project: MacProject, favorite: Bool? = nil, archived: Bool? = nil) {
        let updated = MacProject(name: project.name, colorIndex: project.colorIndex,
                                 favorite: favorite ?? project.favorite, archived: archived ?? project.archived)
        busy = true
        model.saveProject(updated, original: project.name, completion: finish)
    }

    private func finish(_ failure: String?) {
        busy = false
        error = failure
    }
}

private struct RemoveProject: View {
    @ObservedObject var model: TimerModel
    let project: MacProject
    @Environment(\.dismiss) private var dismiss
    @State private var destination: String? = ""
    @State private var confirming = false
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        let count = model.library?.sessions.filter { $0.project == project.name }.count ?? 0
        VStack(alignment: .leading, spacing: 16) {
            Text("Delete “\(project.name)”?").font(.title2.bold())
            Text("This project has \(count) sessions, including breaks. Archive it instead to keep its label and history together.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Picker("Sessions", selection: $destination) {
                Text("Keep under No project").tag(String?.some(""))
                ForEach(model.library?.labels ?? [], id: \.name) { other in
                    if !other.archived && other.name != project.name {
                        Text("Move to \(other.name)").tag(Optional(other.name))
                    }
                }
                Divider()
                Text("Permanently delete sessions").tag(String?.none)
            }
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Delete Project", role: .destructive) {
                    if destination == nil { confirming = true } else { remove() }
                }
            }
        }
        .padding(24).frame(width: 420).disabled(busy).interactiveDismissDisabled(busy)
        .alert("Permanently delete \(count) sessions?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Delete Project and Sessions", role: .destructive, action: remove)
        } message: { Text("This removes all history for “\(project.name)”. This cannot be undone.") }
    }

    private func remove() {
        busy = true
        model.removeProject(project.name, destination: destination) { failure in
            busy = false
            error = failure
            if failure == nil { dismiss() }
        }
    }
}

/// Drag payload for reordering projects; only the name travels, the row is
/// resolved against the current list when the drop lands.
private struct ProjectDrag: Codable, Transferable {
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .data)
    }
}
