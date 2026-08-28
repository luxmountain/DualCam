import AVFoundation
import Combine

enum CameraError: Error {
    case unsupportedDevice
    case deviceNotFound
    case cannotAddInput
    case cannotAddConnection
    case permissionDenied
}

/// Điều khiển AVCaptureMultiCamSession, quay đồng thời camera trước + sau
/// ra 2 file riêng, sau đó gọi MergeService để ghép picture-in-picture.
final class CameraManager: NSObject, ObservableObject {
    let session = AVCaptureMultiCamSession()

    private let backOutput = AVCaptureMovieFileOutput()
    private let frontOutput = AVCaptureMovieFileOutput()

    @Published var isRecording = false
    @Published var isMerging = false
    @Published var lastMergedURL: URL?
    @Published var lastError: String?

    private var pendingBackURL: URL?
    private var pendingFrontURL: URL?
    private var finishedOutputs = 0

    // MARK: - Permissions

    func requestPermissions(completion: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { videoGranted in
            AVCaptureDevice.requestAccess(for: .audio) { audioGranted in
                DispatchQueue.main.async {
                    completion(videoGranted && audioGranted)
                }
            }
        }
    }

    // MARK: - Setup

    func configure() throws {
        guard AVCaptureMultiCamSession.isMultiCamSupported else {
            throw CameraError.unsupportedDevice
        }

        session.beginConfiguration()
        defer { session.commitConfiguration() }

        try addVideoInput(for: .back, output: backOutput)
        try addVideoInput(for: .front, output: frontOutput)
        try addAudioInput()
    }

    private func addVideoInput(for position: AVCaptureDevice.Position,
                                output: AVCaptureMovieFileOutput) throws {
        guard let device = AVCaptureDevice.default(
            .builtInWideAngleCamera, for: .video, position: position
        ) else { throw CameraError.deviceNotFound }

        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw CameraError.cannotAddInput }
        session.addInputWithNoConnections(input)

        guard session.canAddOutput(output) else { throw CameraError.cannotAddInput }
        session.addOutputWithNoConnections(output)

        guard let port = input.ports(
            for: .video, sourceDeviceType: device.deviceType, sourceDevicePosition: position
        ).first else { throw CameraError.cannotAddConnection }

        let connection = AVCaptureConnection(inputPorts: [port], output: output)
        guard session.canAddConnection(connection) else { throw CameraError.cannotAddConnection }
        session.addConnection(connection)
        connection.videoOrientation = .portrait
    }

    private func addAudioInput() throws {
        guard let device = AVCaptureDevice.default(for: .audio) else {
            throw CameraError.deviceNotFound
        }
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw CameraError.cannotAddInput }
        session.addInputWithNoConnections(input)

        // Gắn audio vào output camera sau — dùng làm nguồn âm thanh chính.
        guard let port = input.ports(for: .audio, sourceDeviceType: device.deviceType,
                                      sourceDevicePosition: .unspecified).first else { return }
        let connection = AVCaptureConnection(inputPorts: [port], output: backOutput)
        guard session.canAddConnection(connection) else { throw CameraError.cannotAddConnection }
        session.addConnection(connection)
    }

    // MARK: - Session lifecycle

    func startSession() {
        guard !session.isRunning else { return }
        DispatchQueue.global(qos: .userInitiated).async { [session] in
            session.startRunning()
        }
    }

    func stopSession() {
        guard session.isRunning else { return }
        session.stopRunning()
    }

    // MARK: - Recording

    func startRecording() {
        let dir = FileManager.default.temporaryDirectory
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let backURL = dir.appendingPathComponent("back-\(stamp).mov")
        let frontURL = dir.appendingPathComponent("front-\(stamp).mov")

        pendingBackURL = backURL
        pendingFrontURL = frontURL
        finishedOutputs = 0

        backOutput.startRecording(to: backURL, recordingDelegate: self)
        frontOutput.startRecording(to: frontURL, recordingDelegate: self)
        isRecording = true
    }

    func stopRecording() {
        backOutput.stopRecording()
        frontOutput.stopRecording()
        isRecording = false
    }
}

// MARK: - AVCaptureFileOutputRecordingDelegate

extension CameraManager: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
                     from connections: [AVCaptureConnection], error: Error?) {
        finishedOutputs += 1
        guard finishedOutputs == 2,
              let backURL = pendingBackURL,
              let frontURL = pendingFrontURL else { return }

        finishedOutputs = 0
        isMerging = true

        let mergedURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dualcam-\(Int(Date().timeIntervalSince1970)).mov")

        MergeService.mergePictureInPicture(backURL: backURL, frontURL: frontURL, outputURL: mergedURL) { [weak self] result in
            DispatchQueue.main.async {
                self?.isMerging = false
                switch result {
                case .success(let url):
                    self?.lastMergedURL = url
                case .failure(let error):
                    self?.lastError = error.localizedDescription
                }
            }
        }
    }
}
