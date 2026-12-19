import Foundation
import SwiftUI
import Combine

enum EditorMode: String, CaseIterable, Identifiable {
    case object = "Object"
    case sculpt = "Sculpt"
    var id: String { rawValue }
}

enum InspectorTab: String, CaseIterable, Identifiable {
    case transform = "Transform"
    case material = "Material"
    case modifiers = "Modifiers"
    case animation = "Animate"
    var id: String { rawValue }
}

enum ExportKind: String, CaseIterable, Identifiable {
    case obj, usdz, project
    var id: String { rawValue }
    var title: String {
        switch self {
        case .obj: return "OBJ (.obj)"
        case .usdz: return "USDZ (.usdz)"
        case .project: return "Project (.json)"
        }
    }
    var icon: String {
        switch self {
        case .obj: return "doc.text"
        case .usdz: return "cube.transparent"
        case .project: return "externaldrive"
        }
    }
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

final class EditorState: ObservableObject {

    // MARK: Published state

    @Published var scene: SceneGraph
    @Published var selection: UUID?
    @Published var mode: EditorMode = .object
    @Published var camera = OrbitCamera()
    @Published var currentTime: Float = 0
    @Published var isPlaying = false

    @Published var showInspector = false
    @Published var showOutliner = false
    @Published var inspectorTab: InspectorTab = .transform

    @Published var brush: SculptBrush = .draw
    @Published var brushRadius: Float = 0.40
    @Published var brushStrength: Float = 0.45

    @Published var wireframe = false
    @Published var showGrid = true

    @Published var toast: String?
    @Published var shareItem: ShareItem?
    @Published var isImporting = false

    // MARK: Private state

    private var undoStack: [SceneGraph] = []
    private var redoStack: [SceneGraph] = []
    private var toastTask: DispatchWorkItem?
    private var playbackTimer: Timer?

    private var sculptObjectID: UUID?
    private var sculptLastPoint: Float3?
    private var sculptNeighbors: [[Int]]?
    private var strokeUndoPushed = false

    // MARK: Init

    init() {
        scene = EditorState.makeDefaultScene()
        selection = scene.objects.first?.id
    }

    deinit {
        playbackTimer?.invalidate()
        toastTask?.cancel()
    }

    static func makeDefaultScene() -> SceneGraph {
        var graph = SceneGraph()
        graph.name = "Untitled"
        var cube = SceneObject(name: "Cube", mesh: Primitive.cube(size: 1.6))
        cube.transform.position = Float3(0, 0.8, 0)
        cube.surface = Surface.preset(0)
        graph.objects = [cube]
        return graph
    }

    // MARK: Derived

    var selectedObject: SceneObject? {
        guard let id = selection else { return nil }
        return scene.objects.first { $0.id == id }
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    var hasKeyAtCurrentTime: Bool {
        selectedObject?.track?.hasKey(near: currentTime) ?? false
    }

    var statsText: String {
        "\(scene.objects.count) objects · \(scene.triangleCount) tris"
    }

    // MARK: Selection helpers

    func select(_ id: UUID?) {
        selection = id
    }

    func uniqueName(_ base: String) -> String {
        let stem = base.components(separatedBy: " ").first ?? base
        var n = 1
        let names = Set(scene.objects.map { $0.name })
        var candidate = base
        while names.contains(candidate) {
            n += 1
            candidate = String(format: "%@.%03d", stem, n)
        }
        return candidate
    }

    // MARK: Undo

    func pushUndo() {
        undoStack.append(scene)
        if undoStack.count > 40 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(scene)
        scene = previous
        if let id = selection, scene.index(of: id) == nil { selection = nil }
        toast("Undo")
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(scene)
        scene = next
        if let id = selection, scene.index(of: id) == nil { selection = nil }
        toast("Redo")
    }

    /// Mutates the selected object. Pass `undo: true` for discrete edits.
    func updateSelected(undo: Bool = false, _ body: (inout SceneObject) -> Void) {
        guard let id = selection, let idx = scene.index(of: id) else { return }
        if undo { pushUndo() }
        var copy = scene.objects[idx]
        body(&copy)
        scene.objects[idx] = copy
    }

    // MARK: Scene editing

    func newScene() {
        stopPlayback()
        pushUndo()
        scene = EditorState.makeDefaultScene()
        selection = scene.objects.first?.id
        currentTime = 0
        camera = OrbitCamera()
        mode = .object
        toast("New scene")
    }

    func addObject(_ kind: PrimitiveKind) {
        pushUndo()
        let mesh = kind.makeMesh()
        let b = mesh.bounds
        let height = b.max.y - b.min.y
        var obj = SceneObject(name: uniqueName(kind.title), mesh: mesh)
        obj.surface = Surface.preset(scene.objects.count)
        obj.transform.position = Float3(0, height * 0.5 + (kind == .plane ? 0.01 : 0.15), 0)
        scene.objects.append(obj)
        selection = obj.id
        toast("Added \(obj.name)")
    }

    func deleteSelected() {
        guard let id = selection, scene.index(of: id) != nil else { return }
        pushUndo()
        scene.objects.removeAll { $0.id == id }
        selection = nil
        toast("Deleted")
    }

    func duplicateSelected() {
        guard let id = selection, let idx = scene.index(of: id) else { return }
        pushUndo()
        var copy = scene.objects[idx]
        copy.id = UUID()
        copy.name = uniqueName(copy.name + " copy")
        copy.transform.position.x += 0.7
        copy.track = nil
        scene.objects.append(copy)
        selection = copy.id
        toast("Duplicated")
    }

    func applyModifiers() {
        guard let obj = selectedObject, !obj.modifiers.isEmpty else {
            toast("No modifiers to apply")
            return
        }
        let baked = obj.evaluatedMesh()
        pushUndo()
        updateSelected { o in
            o.mesh = baked
            o.modifiers.removeAll()
            o.revision &+= 1
        }
        toast("Modifiers applied")
    }

    // MARK: Hit testing

    func object(at ray: Ray) -> UUID? {
        var bestID: UUID?
        var bestDistance = Float.greatestFiniteMagnitude
        for obj in scene.objects where obj.isVisible {
            let inv = obj.transform(at: currentTime).matrix.inverse
            let localRay = ray.transformed(by: inv)
            guard let hit = obj.mesh.raycast(localRay) else { continue }
            let world = obj.transform(at: currentTime).matrix * Float4(hit.position, 1)
            let distance = simd_length(world.xyz - ray.origin)
            if distance < bestDistance {
                bestDistance = distance
                bestID = obj.id
            }
        }
        return bestID
    }

    func handleTap(at point: CGPoint, viewSize: CGSize) {
        let ray = camera.ray(at: point, viewSize: viewSize)
        if let hit = object(at: ray) {
            selection = hit
        }
    }

    // MARK: Camera helpers

    func frameSelected() {
        guard let obj = selectedObject else {
            camera.target = Float3(0, 0.8, 0)
            camera.distance = 7
            return
        }
        let world = obj.evaluatedMesh().transformed(by: obj.transform(at: currentTime).matrix)
        let b = world.bounds
        let center = (b.min + b.max) * 0.5
        let radius = max(simd_length(b.max - b.min) * 0.5, 0.25)
        camera.target = center
        camera.distance = clampf(radius / tan(degToRad(camera.fov) * 0.5) * 1.45, 1.2, 80)
    }

    func resetView() {
        camera = OrbitCamera()
        if let obj = selectedObject {
            let t = obj.transform(at: currentTime)
            camera.target = t.position
        }
    }

    // MARK: Modes

    func setMode(_ newMode: EditorMode) {
        if newMode == .sculpt {
            guard selectedObject != nil else {
                toast("Select an object to sculpt")
                mode = .object
                return
            }
            stopPlayback()
        }
        mode = newMode
    }

    // MARK: Sculpt

    func beginSculptStroke(at point: CGPoint, viewSize: CGSize) -> Bool {
        guard mode == .sculpt, let id = selection, let idx = scene.index(of: id) else { return false }
        let obj = scene.objects[idx]
        let inv = obj.transform(at: currentTime).matrix.inverse
        let localRay = camera.ray(at: point, viewSize: viewSize).transformed(by: inv)
        guard let hit = obj.mesh.raycast(localRay) else {
            toast("Touch the surface to sculpt")
            return false
        }
        strokeUndoPushed = false
        sculptObjectID = id
        sculptLastPoint = hit.position
        sculptNeighbors = obj.mesh.neighborTable()
        return true
    }

    func continueSculptStroke(at point: CGPoint, viewSize: CGSize, screenDelta: CGPoint) {
        guard let id = sculptObjectID, let idx = scene.index(of: id) else { return }
        if !strokeUndoPushed {
            pushUndo()
            strokeUndoPushed = true
        }
        let obj = scene.objects[idx]
        let transform = obj.transform(at: currentTime)
        let inv = transform.matrix.inverse

        let worldPerPoint = 2 * camera.distance * tan(degToRad(camera.fov) * 0.5) / Float(max(viewSize.height, 1))
        let worldDelta = camera.right * Float(screenDelta.x) * worldPerPoint
            + camera.up * Float(-screenDelta.y) * worldPerPoint
        let localDelta = (inv * Float4(worldDelta, 0)).xyz

        var center = sculptLastPoint ?? .zero
        var normal = Float3.up

        if brush != .grab {
            // Draw-style brushes need a live surface hit; skip the dab when the
            // finger slides off the mesh instead of smearing at the last point.
            let localRay = camera.ray(at: point, viewSize: viewSize).transformed(by: inv)
            guard let hit = obj.mesh.raycast(localRay) else { return }
            center = hit.position
            normal = hit.normal
            sculptLastPoint = center
        }

        let radius = brushRadius
        var strength: Float = brushStrength
        switch brush {
        case .draw, .inflate:
            strength = brushStrength * radius * 0.11
            let drag = Float(hypot(screenDelta.x, screenDelta.y))
            strength *= clampf(drag / 6.0, 0.2, 1.6)
        case .grab:
            break
        default:
            break
        }

        var mesh = obj.mesh
        SculptEngine.apply(brush: brush, to: &mesh, center: center, normal: normal,
                           delta: localDelta, radius: radius, strength: strength,
                           neighbors: sculptNeighbors)
        mesh.recomputeNormals()
        scene.objects[idx].mesh = mesh
        scene.objects[idx].revision &+= 1
    }

    func endSculptStroke() {
        sculptObjectID = nil
        sculptLastPoint = nil
        sculptNeighbors = nil
        strokeUndoPushed = false
    }

    // MARK: Animation

    func setKeyframe() {
        guard let obj = selectedObject else {
            toast("Select an object first")
            return
        }
        pushUndo()
        let current = obj.transform(at: currentTime)
        updateSelected { o in
            var track = o.track ?? KeyframeTrack()
            track.setKey(Keyframe(time: currentTime, transform: current))
            o.track = track
        }
        toast(String(format: "Keyframe set at %.2fs", currentTime))
    }

    func deleteKeyframe() {
        guard selectedObject != nil else { return }
        pushUndo()
        updateSelected { o in
            guard var track = o.track else { return }
            track.removeKey(near: currentTime)
            o.track = track.keys.isEmpty ? nil : track
        }
        toast("Keyframe removed")
    }

    func scrub(to time: Float) {
        currentTime = clampf(time, 0, max(scene.duration, 0.1))
    }

    func togglePlayback() {
        if isPlaying { stopPlayback() } else { startPlayback() }
    }

    func startPlayback() {
        if currentTime >= scene.duration - 0.02 { currentTime = 0 }
        isPlaying = true
        playbackTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        playbackTimer = timer
    }

    func stopPlayback() {
        playbackTimer?.invalidate()
        playbackTimer = nil
        if isPlaying { isPlaying = false }
    }

    private func tick() {
        let next = currentTime + 1.0 / 60.0
        if next > scene.duration {
            currentTime = 0
        } else {
            currentTime = next
        }
    }

    // MARK: Export / import

    func export(_ kind: ExportKind) {
        do {
            switch kind {
            case .obj:
                let url = FileIO.tempURL(name: scene.name, ext: "obj")
                try FileIO.exportOBJ(scene, time: currentTime).write(to: url, atomically: true, encoding: .utf8)
                shareItem = ShareItem(url: url)
            case .usdz:
                let url = FileIO.tempURL(name: scene.name, ext: "usdz")
                try? FileManager.default.removeItem(at: url)
                try FileIO.exportUSDZ(scene, time: currentTime, to: url)
                shareItem = ShareItem(url: url)
            case .project:
                let url = FileIO.tempURL(name: scene.name + "_project", ext: "json")
                try FileIO.encodeProject(scene).write(to: url, options: .atomic)
                shareItem = ShareItem(url: url)
            }
            toast("\(kind.title) ready")
        } catch {
            toast("Export failed: \(error.localizedDescription)")
        }
    }

    func importFile(at url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let ext = url.pathExtension.lowercased()
            if ext == "json" {
                let loaded = try FileIO.decodeProject(data)
                pushUndo()
                stopPlayback()
                scene = loaded
                selection = nil
                currentTime = 0
                mode = .object
                toast("Project loaded")
            } else if ext == "obj" {
                guard let text = String(data: data, encoding: .utf8), let mesh = FileIO.parseOBJ(text), !mesh.isEmpty else {
                    toast("Could not parse OBJ")
                    return
                }
                pushUndo()
                var obj = SceneObject(name: uniqueName("Imported"), mesh: mesh)
                let b = mesh.bounds
                obj.transform.position = Float3(0, -b.min.y, 0)
                obj.surface = Surface.preset(scene.objects.count)
                scene.objects.append(obj)
                selection = obj.id
                toast("Imported \(mesh.memoryDescription)")
            } else {
                toast("Unsupported file type")
            }
        } catch {
            toast("Import failed: \(error.localizedDescription)")
        }
    }

    // MARK: Toast

    func toast(_ message: String) {
        toastTask?.cancel()
        toast = message
        let task = DispatchWorkItem { [weak self] in
            if self?.toast == message { self?.toast = nil }
        }
        toastTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2, execute: task)
    }
}
