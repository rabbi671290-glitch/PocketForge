import SwiftUI
import Foundation

struct InspectorView: View {
    @ObservedObject var state: EditorState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Inspector Section", selection: $state.inspectorTab) {
                    ForEach(InspectorTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                ScrollView {
                    if let obj = state.selectedObject {
                        VStack(spacing: 12) {
                            switch state.inspectorTab {
                            case .transform: transformTab(obj)
                            case .material: materialTab(obj)
                            case .modifiers: modifiersTab(obj)
                            case .animation: animationTab(obj)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 28)
                    } else {
                        emptyState
                    }
                }
            }
            .background(PF.bg.ignoresSafeArea())
            .navigationTitle(state.selectedObject?.name ?? "Inspector")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(PF.accent)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    overflowMenu
                }
            }
            .toolbarBackground(PF.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }

    // MARK: - Chrome

    private var overflowMenu: some View {
        Menu {
            Button { state.duplicateSelected() } label: {
                Label("Duplicate", systemImage: "plus.square.on.square")
            }
            Button { state.frameSelected() } label: {
                Label("Frame Selected", systemImage: "viewfinder")
            }
            Button { state.setKeyframe() } label: {
                Label("Insert Keyframe", systemImage: "diamond")
            }
            if state.selectedObject?.modifiers.isEmpty == false {
                Button { state.applyModifiers() } label: {
                    Label("Apply Modifiers", systemImage: "checkmark.seal")
                }
            }
            Divider()
            Button(role: .destructive) {
                state.deleteSelected()
            } label: {
                Label("Delete Object", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .foregroundStyle(PF.accent)
        }
        .disabled(state.selectedObject == nil)
        .opacity(state.selectedObject == nil ? 0.4 : 1)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "cube.transparent")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(PF.textSecondary)
            Text("No object selected")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(PF.textPrimary)
            Text("Tap an object in the viewport, or use + in the top bar to add a primitive.")
                .font(.system(size: 12))
                .foregroundStyle(PF.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
        }
        .padding(.top, 48)
    }

    // MARK: - Transform

    @ViewBuilder
    private func transformTab(_ obj: SceneObject) -> some View {
        InfoCard(title: "Position", icon: "arrow.up.and.down.and.arrow.left.and.right") {
            vectorSliders(obj.transform.position, range: -5...5) { value in
                state.updateSelected { $0.transform.position = value }
            }
        }
        InfoCard(title: "Rotation", icon: "rotate.3d") {
            vectorSliders(obj.transform.rotation, range: -180...180, format: "%.0f°") { value in
                state.updateSelected { $0.transform.rotation = value }
            }
        }
        InfoCard(title: "Scale", icon: "arrow.up.left.and.arrow.down.right") {
            vectorSliders(obj.transform.scale, range: 0.1...4) { value in
                state.updateSelected { $0.transform.scale = value }
            }
        }
        InfoCard(title: "Mesh Info", icon: "cube") {
            statRow("Base geometry", obj.mesh.memoryDescription)
            statRow("Evaluated", obj.evaluatedMesh().memoryDescription)
            statRow("Modifiers", "\(obj.modifiers.count)")
            statRow("Vertices", "\(obj.mesh.vertexCount)")
        }
    }

    // MARK: - Material

    @ViewBuilder
    private func materialTab(_ obj: SceneObject) -> some View {
        InfoCard(title: "Presets", icon: "swatchpalette") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 10) {
                ForEach(Array(Surface.presets.enumerated()), id: \.offset) { _, preset in
                    let isActive = preset == obj.surface
                    Button {
                        state.updateSelected(undo: true) { $0.surface = preset }
                    } label: {
                        VStack(spacing: 4) {
                            Circle()
                                .fill(Color(float4: preset.baseColor))
                                .frame(width: 34, height: 34)
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
                                .overlay(
                                    Circle()
                                        .strokeBorder(isActive ? PF.accent : Color.clear, lineWidth: 2)
                                        .padding(-3)
                                )
                            Text(preset.name)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(PF.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        InfoCard(title: "Surface", icon: "paintpalette") {
            ColorPicker("Base Color", selection: colorBinding, supportsOpacity: false)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(PF.textPrimary)
            PFSlider(title: "Metallic", value: floatBinding(\.surface.metallic), range: 0...1) { editing in
                if editing { state.pushUndo() }
            }
            PFSlider(title: "Roughness", value: floatBinding(\.surface.roughness), range: 0.05...1) { editing in
                if editing { state.pushUndo() }
            }
            PFSlider(title: "Emission", value: floatBinding(\.surface.emission), range: 0...1) { editing in
                if editing { state.pushUndo() }
            }
        }
    }

    // MARK: - Modifiers

    @ViewBuilder
    private func modifiersTab(_ obj: SceneObject) -> some View {
        InfoCard(title: "Modifier Stack", icon: "square.3.layers.3d") {
            Text("Modifiers evaluate non-destructively, top to bottom, on top of the base mesh. Sculpting always edits the base mesh.")
                .font(.system(size: 11))
                .foregroundStyle(PF.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Menu {
                ForEach(ModifierKind.allCases) { kind in
                    Button {
                        state.updateSelected(undo: true) { o in
                            o.modifiers.append(kind.make())
                            o.revision &+= 1
                        }
                    } label: {
                        Label(kind.title, systemImage: kind.icon)
                    }
                }
            } label: {
                Label("Add Modifier", systemImage: "plus.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PF.accent)
            }
        }

        if obj.modifiers.isEmpty {
            Text("No modifiers. Try Subdivision to smooth a cube, or Mirror + Array to build symmetric structures.")
                .font(.system(size: 11))
                .foregroundStyle(PF.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .padding(.top, 4)
        }

        ForEach(Array(obj.modifiers.enumerated()), id: \.offset) { index, modifier in
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: modifier.icon)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(PF.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(modifier.title)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(PF.textPrimary)
                        Text(modifier.summary)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(PF.textSecondary)
                    }
                    Spacer()
                    Button {
                        state.updateSelected(undo: true) { o in
                            if index < o.modifiers.count {
                                o.modifiers.remove(at: index)
                                o.revision &+= 1
                            }
                        }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(PF.danger)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                }
                modifierControls(modifier, index: index)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PF.row, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(PF.stroke, lineWidth: 0.5)
            )
        }

        if !obj.modifiers.isEmpty {
            Button {
                state.applyModifiers()
            } label: {
                Label("Apply All Modifiers", systemImage: "checkmark.seal.fill")
                    .font(.system(size: 13, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(PF.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .foregroundStyle(PF.accent)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func modifierControls(_ modifier: MeshModifier, index: Int) -> some View {
        switch modifier {
        case .mirror(let axis):
            Picker("Mirror Axis", selection: Binding(get: { axis }, set: { newAxis in
                updateModifier(index) { if case .mirror = $0 { $0 = .mirror(axis: newAxis) } }
            })) {
                ForEach(ModifierAxis.allCases) { a in
                    Text(a.rawValue).tag(a)
                }
            }
            .pickerStyle(.segmented)

        case .array(let count, let offset):
            PFSlider(title: "Count",
                     value: Binding(get: { Float(count) }, set: { newValue in
                         let c = Int(newValue.rounded())
                         updateModifier(index) { if case .array(_, let off) = $0 { $0 = .array(count: c, offset: off) } }
                     }),
                     range: 1...12, format: "%.0f") { editing in
                if editing { state.pushUndo() }
            }
            vectorSliders(offset, range: -3...3) { newOffset in
                updateModifier(index) { if case .array(let c, _) = $0 { $0 = .array(count: c, offset: newOffset) } }
            }

        case .subdivision(let levels):
            StepperRow(title: "Levels", value: levels, range: 0...3) { newValue in
                updateModifier(index) { if case .subdivision = $0 { $0 = .subdivision(levels: newValue) } }
            }
            Text("Each level splits every triangle into 4 and relaxes the result.")
                .font(.system(size: 10))
                .foregroundStyle(PF.textSecondary)

        case .smooth(let iterations, let factor):
            PFSlider(title: "Iterations",
                     value: Binding(get: { Float(iterations) }, set: { newValue in
                         let it = Int(newValue.rounded())
                         updateModifier(index) { if case .smooth(_, let f) = $0 { $0 = .smooth(iterations: it, factor: f) } }
                     }),
                     range: 1...20, format: "%.0f") { editing in
                if editing { state.pushUndo() }
            }
            PFSlider(title: "Factor",
                     value: Binding(get: { factor }, set: { newValue in
                         updateModifier(index) { if case .smooth(let it, _) = $0 { $0 = .smooth(iterations: it, factor: newValue) } }
                     }),
                     range: 0.05...1) { editing in
                if editing { state.pushUndo() }
            }

        case .solidify(let thickness):
            PFSlider(title: "Thickness",
                     value: Binding(get: { thickness }, set: { newValue in
                         updateModifier(index) { if case .solidify = $0 { $0 = .solidify(thickness: newValue) } }
                     }),
                     range: 0.01...0.5) { editing in
                if editing { state.pushUndo() }
            }

        case .displace(let strength, let scale):
            PFSlider(title: "Strength",
                     value: Binding(get: { strength }, set: { newValue in
                         updateModifier(index) { if case .displace(_, let s) = $0 { $0 = .displace(strength: newValue, scale: s) } }
                     }),
                     range: -0.6...0.6) { editing in
                if editing { state.pushUndo() }
            }
            PFSlider(title: "Noise Scale",
                     value: Binding(get: { scale }, set: { newValue in
                         updateModifier(index) { if case .displace(let st, _) = $0 { $0 = .displace(strength: st, scale: newValue) } }
                     }),
                     range: 0.5...12) { editing in
                if editing { state.pushUndo() }
            }
        }
    }

    // MARK: - Animation

    @ViewBuilder
    private func animationTab(_ obj: SceneObject) -> some View {
        InfoCard(title: "Playback", icon: "play.circle") {
            HStack {
                Button {
                    state.togglePlayback()
                } label: {
                    Label(state.isPlaying ? "Pause" : "Play", systemImage: state.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(PF.accent, in: Capsule())
                        .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
                Spacer()
                Text(String(format: "%.2f s", state.currentTime))
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(PF.textPrimary)
            }
            PFSlider(title: "Scene Duration",
                     value: Binding(get: { state.scene.duration }, set: { state.scene.duration = clampf($0, 2, 60) }),
                     range: 2...60, format: "%.0f s") { editing in
                if editing { state.pushUndo() }
            }
        }

        InfoCard(title: "Keyframes", icon: "diamond") {
            HStack(spacing: 8) {
                Button {
                    state.setKeyframe()
                } label: {
                    Label("Insert Key", systemImage: "diamond.fill")
                        .font(.system(size: 12, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(PF.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .foregroundStyle(PF.accent)
                }
                .buttonStyle(.plain)

                Button {
                    state.deleteKeyframe()
                } label: {
                    Label("Delete Key", systemImage: "diamond")
                        .font(.system(size: 12, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .foregroundStyle(obj.track == nil ? PF.textSecondary : PF.textPrimary)
                }
                .buttonStyle(.plain)
            }

            let keys = obj.track?.keys ?? []
            if keys.isEmpty {
                Text("No keys yet. Insert a key to start animating this object's transform.")
                    .font(.system(size: 11))
                    .foregroundStyle(PF.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                    Button {
                        state.scrub(to: key.time)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "diamond.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(PF.accent)
                            Text(String(format: "%.2f s", key.time))
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(PF.textPrimary)
                            Spacer()
                            Text(String(format: "%.2f, %.2f, %.2f",
                                        key.transform.position.x, key.transform.position.y, key.transform.position.z))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(PF.textSecondary)
                        }
                        .padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        Text("Workflow: scrub the timeline, move / rotate / scale the object, then insert a key. Scrub elsewhere, change the transform again, and insert another key — PocketForge interpolates between keys during playback and export.")
            .font(.system(size: 11))
            .foregroundStyle(PF.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
    }

    // MARK: - Bindings & helpers

    private var colorBinding: Binding<Color> {
        Binding(
            get: { Color(float4: state.selectedObject?.surface.baseColor ?? Float4(0.8, 0.8, 0.8, 1)) },
            set: { newValue in
                let c = newValue.float4
                state.updateSelected { $0.surface.baseColor = Float4(c.x, c.y, c.z, 1) }
            }
        )
    }

    private func floatBinding(_ keyPath: WritableKeyPath<SceneObject, Float>) -> Binding<Float> {
        Binding(
            get: { state.selectedObject?[keyPath: keyPath] ?? 0 },
            set: { value in state.updateSelected { $0[keyPath: keyPath] = value } }
        )
    }

    private func updateModifier(_ index: Int, _ body: (inout MeshModifier) -> Void) {
        state.updateSelected { o in
            guard index < o.modifiers.count else { return }
            body(&o.modifiers[index])
            o.revision &+= 1
        }
    }

    @ViewBuilder
    private func vectorSliders(_ value: Float3, range: ClosedRange<Float>, format: String = "%.2f",
                               onChange: @escaping (Float3) -> Void) -> some View {
        PFSlider(title: "X",
                 value: Binding(get: { value.x }, set: { onChange(Float3($0, value.y, value.z)) }),
                 range: range, format: format) { editing in
            if editing { state.pushUndo() }
        }
        PFSlider(title: "Y",
                 value: Binding(get: { value.y }, set: { onChange(Float3(value.x, $0, value.z)) }),
                 range: range, format: format) { editing in
            if editing { state.pushUndo() }
        }
        PFSlider(title: "Z",
                 value: Binding(get: { value.z }, set: { onChange(Float3(value.x, value.y, $0)) }),
                 range: range, format: format) { editing in
            if editing { state.pushUndo() }
        }
    }

    private func statRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(PF.textSecondary)
            Spacer()
            Text(value)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(PF.textPrimary)
        }
    }
}
