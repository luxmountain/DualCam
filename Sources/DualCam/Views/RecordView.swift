import SwiftUI
import AVFoundation

struct RecordView: View {
    @StateObject private var camera = CameraManager()
    @State private var isConfigured = false
    @State private var setupError: String?

    private var backDevice: AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }
    private var frontDevice: AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
    }

    var body: some View {
        ZStack {
            if isConfigured, let backDevice, let frontDevice {
                CameraPreviewView(session: camera.session, device: backDevice)
                    .ignoresSafeArea()

                CameraPreviewView(session: camera.session, device: frontDevice)
                    .frame(width: 120, height: 160)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white, lineWidth: 2))
                    .padding(.top, 60)
                    .padding(.trailing, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)

                controlsOverlay
            } else if let setupError {
                Text(setupError)
                    .foregroundStyle(.white)
                    .padding()
            } else {
                ProgressView("Đang khởi tạo camera…")
                    .tint(.white)
                    .foregroundStyle(.white)
            }
        }
        .background(Color.black)
        .onAppear(perform: setup)
    }

    private var controlsOverlay: some View {
        VStack {
            Spacer()
            if camera.isMerging {
                ProgressView("Đang ghép video…")
                    .tint(.white)
                    .foregroundStyle(.white)
                    .padding(.bottom, 12)
            }
            Button(action: toggleRecording) {
                Circle()
                    .fill(camera.isRecording ? .red : .white)
                    .frame(width: 72, height: 72)
                    .overlay(Circle().stroke(.white, lineWidth: 4).padding(4))
            }
            .disabled(camera.isMerging)
            .padding(.bottom, 40)
        }
    }

    private func setup() {
        camera.requestPermissions { granted in
            guard granted else {
                setupError = "Cần cấp quyền Camera + Micro trong Cài đặt để dùng DualCam."
                return
            }
            do {
                try camera.configure()
                camera.startSession()
                isConfigured = true
            } catch {
                setupError = "Thiết bị không hỗ trợ quay đồng thời 2 camera (\(error.localizedDescription))."
            }
        }
    }

    private func toggleRecording() {
        if camera.isRecording {
            camera.stopRecording()
        } else {
            camera.startRecording()
        }
    }
}

#Preview {
    RecordView()
}
