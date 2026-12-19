import SwiftUI
import Foundation

struct OutlinerView: View {
    @ObservedObject var state: EditorState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Scene") {
                    HStack {
                        Text("Name").foregroundStyle(PF.textSecondary)
                        TextField("Scene name", text: $state.scene.name)
                            .multilineTextAlignment(.trailing)
                            .textFieldStyle(.plain)
                            .foregroundStyle(PF.textPrimary)
                    }
                    .listRowBackground(PF.row)

                    HStack {
                        Text("Stats").foregroundStyle(PF.textSecondary)
                        Spacer()
                        Text(state.statsText)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(PF.textSecondary)
                    }
                    .listRowBackground(PF.row)

                    HStack {
                        Text("Exposure").foregroundStyle(PF.textSecondary)
                        Spacer()
                        Slider(value: Binding(get: { state.scene.exposure }, set: { state.scene.exposure = $0 }), in: 0.3...2.5)
                            .tint(PF.accent)
                            .frame(width: 150)
                        Text(String(format: "%.2f", state.scene.exposure))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(PF.textPrimary)
                            .frame(width: 38, alignment: .trailing)
                    }
                    .listRowBackground(PF.row)
                }

                Section {
                    ForEach(state.scene.objects) { obj in
                        objectRow(obj)
                    }
                    .onDelete(perform: deleteObjects)
                } header: {
                    HStack {
                        Text("Objects")
                        Spacer()
                        Menu {
                            ForEach(PrimitiveKind.allCases) { kind in
                                Button {
                                    state.addObject(kind)
                                } label: {
                                    Label(kind.title, systemImage: kind.icon)
                                }
                            }
                        } label: {
                            Label("Add", systemImage: "plus")
                                .font(.system(size: 12, weight: .bold))
                        }
                    }
                } footer: {
                    Text("Tap to select · swipe a row to delete · tap the eye to hide it from render and export.")
                }

                Section("File") {
                    Button {
                        runAfterDismiss { state.newScene() }
                    } label: {
                        Label("New Scene", systemImage: "doc.badge.plus")
                    }
                    .listRowBackground(PF.row)

                    Button {
                        runAfterDismiss { state.isImporting = true }
                    } label: {
                        Label("Import OBJ or Project…", systemImage: "square.and.arrow.down")
                    }
                    .listRowBackground(PF.row)

                    ForEach(ExportKind.allCases) { kind in
                        Button {
                            runAfterDismiss { state.export(kind) }
                        } label: {
                            Label("Export \(kind.title)", systemImage: kind.icon)
                        }
                        .listRowBackground(PF.row)
                    }

                    Button {
                        state.resetView()
                        dismiss()
                    } label: {
                        Label("Reset Camera", systemImage: "camera.viewfinder")
                    }
                    .listRowBackground(PF.row)
                }

                Section {
                    Text("PocketForge runs 100% on-device with Metal. OBJ, USDZ and JSON project files are written to a temporary folder and handed to the iOS share sheet.")
                        .font(.system(size: 11))
                        .foregroundStyle(PF.textSecondary)
                }
                .listRowBackground(Color.clear)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(PF.bg.ignoresSafeArea())
            .tint(PF.accent)
            .navigationTitle("Outliner")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(PF.accent)
                }
            }
            .toolbarBackground(PF.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }

    private func objectRow(_ obj: SceneObject) -> some View {
        HStack(spacing: 8) {
            Button {
                state.selection = obj.id
                dismiss()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: obj.id == state.selection ? "cube.fill" : "cube")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(obj.id == state.selection ? PF.accent : PF.textSecondary)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(obj.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(PF.textPrimary)
                            .lineLimit(1)
                        Text(subtitle(for: obj))
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(PF.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if obj.track != nil {
                        Image(systemName: "diamond.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(PF.accent)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                toggleVisibility(obj.id)
            } label: {
                Image(systemName: obj.isVisible ? "eye" : "eye.slash")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(obj.isVisible ? PF.textPrimary : PF.textSecondary)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(obj.isVisible ? "Hide \(obj.name)" : "Show \(obj.name)")
        }
        .listRowBackground(PF.row)
    }

    private func subtitle(for obj: SceneObject) -> String {
        var parts = [obj.mesh.memoryDescription]
        if !obj.modifiers.isEmpty { parts.append("\(obj.modifiers.count) mod") }
        if let track = obj.track, !track.keys.isEmpty { parts.append("\(track.keys.count) keys") }
        return parts.joined(separator: " · ")
    }

    private func toggleVisibility(_ id: UUID) {
        guard let idx = state.scene.index(of: id) else { return }
        state.scene.objects[idx].isVisible.toggle()
    }

    private func deleteObjects(_ offsets: IndexSet) {
        state.pushUndo()
        let ids = offsets.map { state.scene.objects[$0].id }
        state.scene.objects.remove(atOffsets: offsets)
        if let sel = state.selection, ids.contains(sel) {
            state.selection = nil
        }
    }

    private func runAfterDismiss(_ action: @escaping () -> Void) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            action()
        }
    }
}
