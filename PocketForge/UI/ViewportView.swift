import SwiftUI
import MetalKit
import UIKit

final class ViewportCoordinator: NSObject, UIGestureRecognizerDelegate {
    var renderer: Renderer?
    let state: EditorState
    weak var view: MTKView?

    private var lastPanPoint: CGPoint = .zero
    private var sculptActive = false
    private var lastPinchTime: CFTimeInterval = 0

    init(state: EditorState) {
        self.state = state
        super.init()
    }

    func attach(to view: MTKView) {
        self.view = view
        view.isMultipleTouchEnabled = true

        let onePan = UIPanGestureRecognizer(target: self, action: #selector(handleOnePan(_:)))
        onePan.minimumNumberOfTouches = 1
        onePan.maximumNumberOfTouches = 1
        onePan.delegate = self
        onePan.cancelsTouchesInView = false
        view.addGestureRecognizer(onePan)

        let twoPan = UIPanGestureRecognizer(target: self, action: #selector(handleTwoPan(_:)))
        twoPan.minimumNumberOfTouches = 2
        twoPan.maximumNumberOfTouches = 2
        twoPan.delegate = self
        twoPan.cancelsTouchesInView = false
        view.addGestureRecognizer(twoPan)

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        pinch.delegate = self
        pinch.cancelsTouchesInView = false
        view.addGestureRecognizer(pinch)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.numberOfTapsRequired = 1
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        let pinchInvolved = gestureRecognizer is UIPinchGestureRecognizer || otherGestureRecognizer is UIPinchGestureRecognizer
        let bothMultiTouch = gestureRecognizer.numberOfTouches >= 2 && otherGestureRecognizer.numberOfTouches >= 2
        return pinchInvolved && bothMultiTouch
    }

    // MARK: One finger: orbit (Object mode) or sculpt (Sculpt mode)

    @objc private func handleOnePan(_ g: UIPanGestureRecognizer) {
        guard let view = view else { return }
        let size = view.bounds.size
        let location = g.location(in: view)

        switch g.state {
        case .began:
            lastPanPoint = location
            if state.mode == .sculpt {
                sculptActive = state.beginSculptStroke(at: location, viewSize: size)
            }
        case .changed:
            let previous = lastPanPoint
            lastPanPoint = location
            let delta = CGPoint(x: location.x - previous.x, y: location.y - previous.y)
            if state.mode == .sculpt {
                if sculptActive {
                    state.continueSculptStroke(at: location, viewSize: size, screenDelta: delta)
                }
            } else {
                state.camera.orbit(delta: Float2(Float(delta.x), Float(delta.y)))
            }
        case .ended, .cancelled, .failed:
            if state.mode == .sculpt {
                if sculptActive { state.endSculptStroke() }
                sculptActive = false
            }
        default:
            break
        }
    }

    // MARK: Two fingers: pan

    @objc private func handleTwoPan(_ g: UIPanGestureRecognizer) {
        guard let view = view else { return }
        let translation = g.translation(in: view)
        g.setTranslation(.zero, in: view)
        switch g.state {
        case .began, .changed:
            state.camera.pan(delta: Float2(Float(translation.x), Float(translation.y)),
                             viewportHeight: Float(max(view.bounds.height, 1)))
        default:
            break
        }
    }

    // MARK: Pinch: dolly

    @objc private func handlePinch(_ g: UIPinchGestureRecognizer) {
        switch g.state {
        case .began, .changed:
            let scale = Float(g.scale)
            if scale > 0.0001 {
                state.camera.zoom(factor: scale)
            }
            g.scale = 1
        default:
            break
        }
    }

    // MARK: Tap: select

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        guard state.mode == .object, let view = view else { return }
        let location = g.location(in: view)
        state.handleTap(at: location, viewSize: view.bounds.size)
    }
}

struct ViewportView: UIViewRepresentable {
    @ObservedObject var state: EditorState

    func makeCoordinator() -> ViewportCoordinator {
        ViewportCoordinator(state: state)
    }

    func makeUIView(context: Context) -> MTKView {
        guard let device = MTLCreateSystemDefaultDevice() else {
            fatalError("PocketForge requires a Metal-capable device.")
        }
        let view = MTKView(frame: .zero, device: device)
        view.colorPixelFormat = .bgra8Unorm_srgb
        view.depthStencilPixelFormat = .depth32Float
        view.sampleCount = device.supportsTextureSampleCount(4) ? 4 : 1
        view.preferredFramesPerSecond = 60
        view.isPaused = false
        view.enableSetNeedsDisplay = false
        view.framebufferOnly = true
        view.autoResizeDrawable = true
        view.isMultipleTouchEnabled = true

        let renderer = Renderer(device: device,
                                state: state,
                                sampleCount: view.sampleCount,
                                colorFormat: view.colorPixelFormat,
                                depthFormat: view.depthStencilPixelFormat)
        context.coordinator.renderer = renderer
        view.delegate = renderer
        context.coordinator.attach(to: view)
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        // The renderer reads directly from the shared EditorState every frame.
    }
}
