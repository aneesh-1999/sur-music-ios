import SwiftUI
import AVFoundation
import UIKit

/// Looping muted Motion Canvas backdrop for iOS Now Playing.
struct CanvasMotionView: View {
    let url: URL
    @State private var queuePlayer: AVQueuePlayer?
    @State private var looper: AVPlayerLooper?

    var body: some View {
        Group {
            if let queuePlayer {
                CanvasPlayerLayerView(player: queuePlayer)
            } else {
                Color.clear
            }
        }
        .task(id: url) {
            let item = AVPlayerItem(url: url)
            let qp = AVQueuePlayer(playerItem: item)
            qp.isMuted = true
            let loop = AVPlayerLooper(player: qp, templateItem: item)
            self.queuePlayer = qp
            self.looper = loop
            qp.play()
        }
        .onDisappear {
            queuePlayer?.pause()
            queuePlayer = nil
            looper = nil
        }
    }
}

private struct CanvasPlayerLayerView: UIViewRepresentable {
    let player: AVQueuePlayer

    func makeUIView(context: Context) -> CanvasContainerView {
        let view = CanvasContainerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: CanvasContainerView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }
}

private final class CanvasContainerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}
