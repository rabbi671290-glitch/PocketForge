import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var state = EditorState()

    private var importTypes: [UTType] {
        var types: [UTType] = [.json]
        if let obj = UTType(filenameExtension: "obj") { types.append(obj) }
        return types
    }

    var body: some View {
        ZStack {
            ViewportView(state: state)
                .ignoresSafeArea()

            VStack(spacing: 8) {
                TopBar(state: state)
                    .padding(.horizontal, 10)
                    .padding(.top, 2)
                Spacer(minLength: 0)
                bottomArea
            }

            if let toast = state.toast {
                ToastView(text: toast)
                    .padding(.top, 60)
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .background(PF.bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .animation(.easeInOut(duration: 0.18), value: state.toast)
        .sheet(isPresented: $state.showInspector) {
            InspectorView(state: state)
        }
        .sheet(isPresented: $state.showOutliner) {
            OutlinerView(state: state)
        }
        .sheet(item: $state.shareItem) { item in
            ShareSheet(url: item.url)
                .ignoresSafeArea()
        }
        .fileImporter(isPresented: $state.isImporting,
                      allowedContentTypes: importTypes,
                      allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first { state.importFile(at: url) }
            case .failure(let error):
                state.toast("Import cancelled: \(error.localizedDescription)")
            }
        }
    }

    private var bottomArea: some View {
        VStack(spacing: 8) {
            if state.mode == .sculpt {
                SculptBar(state: state)
                    .pfPanel()
                    .padding(.horizontal, 10)
            }
            TimelineView(state: state)
                .pfPanel()
                .padding(.horizontal, 10)
            if state.mode == .object {
                BottomBar(state: state)
                    .padding(.horizontal, 10)
            }
        }
        .padding(.bottom, 4)
    }
}

// MARK: - Top bar

struct TopBar: View {
    @ObservedObject var state: EditorState

    var body: some View {
        HStack(spacing: 6) {
            ToolButton(icon: "list.bullet") {
                state.showOutliner = true
            }
            .accessibilityLabel("Outliner")

            Menu {
                ForEach(PrimitiveKind.allCases) { kind in
                    Button {
                        state.addObject(kind)
                    } label: {
                        Label(kind.title, systemImage: kind.icon)
                    }
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 38, height: 38)
                    .foregroundStyle(PF.textPrimary)
                    .pfPanel(cornerRadius: 11)
            }
            .accessibilityLabel("Add object")

            Spacer(minLength: 0)

            HStack(spacing: 2) {
                ForEach(EditorMode.allCases) { m in
                    Button {
                        state.setMode(m)
                    } label: {
                        Text(m.rawValue)
                            .font(.system(size: 12, weight: .bold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(state.mode == m ? PF.accent : Color.clear, in: Capsule())
                            .foregroundStyle(state.mode == m ? Color.black : PF.textPrimary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .pfPanel(cornerRadius: 21)

            Spacer(minLength: 0)

            ToolButton(icon: "arrow.uturn.backward") { state.undo() }
                .opacity(state.canUndo ? 1 : 0.35)
                .disabled(!state.canUndo)
                .accessibilityLabel("Undo")

            ToolButton(icon: "arrow.uturn.forward") { state.redo() }
                .opacity(state.canRedo ? 1 : 0.35)
                .disabled(!state.canRedo)
                .accessibilityLabel("Redo")
        }
    }
}

// MARK: - Bottom bar

struct BottomBar: View {
    @ObservedObject var state: EditorState

    private var hasSelection: Bool { state.selectedObject != nil }

    var body: some View {
        HStack(spacing: 6) {
            barButton("viewfinder", "Frame", enabled: true) {
                state.frameSelected()
            }
            barButton("plus.square.on.square", "Duplicate", enabled: hasSelection) {
                state.duplicateSelected()
            }
            barButton("trash", "Delete", enabled: hasSelection, tint: PF.danger) {
                state.deleteSelected()
            }
            barButton("slider.horizontal.3", "Inspect", enabled: hasSelection, highlight: true) {
                state.showInspector = true
            }
        }
    }

    private func barButton(_ icon: String, _ title: String, enabled: Bool,
                           tint: Color = PF.textPrimary, highlight: Bool = false,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .foregroundStyle(enabled ? (highlight ? PF.accent : tint) : PF.textSecondary.opacity(0.5))
            .pfPanel(cornerRadius: 13)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

// MARK: - Toast

struct ToastView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(PF.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .pfPanel(cornerRadius: 20)
    }
}
