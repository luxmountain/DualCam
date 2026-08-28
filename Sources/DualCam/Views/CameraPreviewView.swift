import SwiftUI
import AVFoundation

/// Bọc AVCaptureVideoPreviewLayer cho SwiftUI. Với multicam session,
/// preview layer phải được nối connection thủ công tới đúng input port
/// (giống output), chứ không thể chỉ gán `session` như single-cam.
struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureMultiCamSession
    let device: AVCaptureDevice

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.videoPreviewLayer.session = session
        view.videoPreviewLayer.videoGravity = .resizeAspectFill

        if let input = session.inputs
            .compactMap({ $0 as? AVCaptureDeviceInput })
            .first(where: { $0.device.uniqueID == device.uniqueID }),
           let port = input.ports(for: .video, sourceDeviceType: device.deviceType,
                                   sourceDevicePosition: device.position).first {
            let connection = AVCaptureConnection(inputPort: port, videoPreviewLayer: view.videoPreviewLayer)
            session.beginConfiguration()
            if session.canAddConnection(connection) {
                session.addConnection(connection)
            }
            session.commitConfiguration()
        }
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {}

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var videoPreviewLayer: AVCaptureVideoPreviewLayer {
            layer as! AVCaptureVideoPreviewLayer
        }
    }
}
