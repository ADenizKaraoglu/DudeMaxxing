import AVFoundation
import SwiftUI

struct VideoSurface: UIViewRepresentable {
    let player: AVPlayer
    var fills = true
    let allowsFastForward: Bool
    let onTap: () -> Void
    let onHold: (Bool) -> Void

    func makeUIView(context: Context) -> SurfaceView {
        SurfaceView(frame: .zero)
    }

    func updateUIView(_ uiView: SurfaceView, context: Context) {
        uiView.allowsFastForward = allowsFastForward
        uiView.onTap = onTap
        uiView.onHold = onHold
        uiView.video.layer.videoGravity = fills ? .resizeAspectFill : .resizeAspect
        if uiView.video.layer.player !== player {
            uiView.resetZoom(animated: false)
            uiView.video.layer.player = player
        }
    }

    static func dismantleUIView(_ uiView: SurfaceView, coordinator: ()) {
        uiView.onTap = nil
        uiView.onHold = nil
        uiView.video.layer.player = nil
    }

    final class SurfaceView: UIView, UIGestureRecognizerDelegate {
        let video = PlayerView()
        var allowsFastForward = false
        var onTap: (() -> Void)?
        var onHold: ((Bool) -> Void)?
        private var pinchOrigin: CGPoint?
        private var holdOrigin: CGPoint?
        private var isHolding = false
        private lazy var hold = UILongPressGestureRecognizer(target: self, action: #selector(handleHold))
        private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch))

        override init(frame: CGRect) {
            super.init(frame: frame)
            clipsToBounds = true
            video.isUserInteractionEnabled = false
            video.layer.videoGravity = .resizeAspectFill
            addSubview(video)

            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
            hold.minimumPressDuration = 0.24
            hold.allowableMovement = 12
            hold.delegate = self
            pinch.delegate = self
            tap.require(toFail: hold)
            tap.require(toFail: pinch)
            addGestureRecognizer(tap)
            addGestureRecognizer(hold)
            addGestureRecognizer(pinch)
        }

        required init?(coder: NSCoder) {
            nil
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            video.bounds = CGRect(origin: .zero, size: bounds.size)
            video.center = CGPoint(x: bounds.midX, y: bounds.midY)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard gestureRecognizer === hold else { return true }
            let x = touch.location(in: self).x
            return allowsFastForward && (x <= bounds.width * 0.3 || x >= bounds.width * 0.7)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            if gestureRecognizer === hold, otherGestureRecognizer is UIPanGestureRecognizer,
               otherGestureRecognizer.view is UIScrollView {
                // A slow swipe on the sides must still page the feed instead of being eaten by the 2x hold.
                return true
            }
            return (gestureRecognizer === pinch && otherGestureRecognizer === hold)
                || (gestureRecognizer === hold && otherGestureRecognizer === pinch)
        }

        @objc private func handleTap() {
            onTap?()
        }

        @objc private func handleHold() {
            switch hold.state {
            case .began:
                holdOrigin = hold.location(in: self)
                if allowsFastForward, pinchOrigin == nil {
                    isHolding = true
                    onHold?(true)
                }
            case .changed:
                if let origin = holdOrigin {
                    let point = hold.location(in: self)
                    if hypot(point.x - origin.x, point.y - origin.y) > 12 { stopHolding() }
                }
            case .ended, .cancelled, .failed:
                stopHolding()
            default:
                break
            }
        }

        @objc private func handlePinch() {
            switch pinch.state {
            case .began:
                stopHolding()
                resetZoom(animated: false)
                pinchOrigin = pinch.location(in: self)
                updateZoom()
            case .changed:
                if pinch.numberOfTouches >= 2 { updateZoom() }
            case .ended, .cancelled, .failed:
                resetZoom(animated: true)
            default:
                break
            }
        }

        private func stopHolding() {
            holdOrigin = nil
            guard isHolding else { return }
            isHolding = false
            onHold?(false)
        }

        private func updateZoom() {
            guard let origin = pinchOrigin else { return }
            let scale = min(max(pinch.scale, 0.75), 4)
            let current = pinch.location(in: self)
            let x = current.x - bounds.midX - (origin.x - bounds.midX) * scale
            let y = current.y - bounds.midY - (origin.y - bounds.midY) * scale
            let maxX = abs(scale - 1) * bounds.width / 2
            let maxY = abs(scale - 1) * bounds.height / 2
            video.transform = CGAffineTransform(
                a: scale, b: 0, c: 0, d: scale,
                tx: min(max(x, -maxX), maxX), ty: min(max(y, -maxY), maxY)
            )
        }

        func resetZoom(animated: Bool) {
            pinchOrigin = nil
            if animated, !UIAccessibility.isReduceMotionEnabled {
                UIView.animate(withDuration: 0.18, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                    self.video.transform = .identity
                }
            } else {
                video.layer.removeAllAnimations()
                video.transform = .identity
            }
        }
    }

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        override var layer: AVPlayerLayer { super.layer as! AVPlayerLayer }
    }
}
