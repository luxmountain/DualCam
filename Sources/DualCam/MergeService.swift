import AVFoundation
import CoreGraphics

enum MergeError: Error {
    case trackCreationFailed
    case exportFailed
}

/// Ghép 2 video (camera sau làm nền full-screen, camera trước làm
/// picture-in-picture ở góc trên-phải) thành 1 file .mov duy nhất.
enum MergeService {
    static func mergePictureInPicture(
        backURL: URL,
        frontURL: URL,
        outputURL: URL,
        completion: @escaping (Result<URL, Error>) -> Void
    ) {
        let backAsset = AVURLAsset(url: backURL)
        let frontAsset = AVURLAsset(url: frontURL)
        let composition = AVMutableComposition()

        guard
            let backVideoTrack = backAsset.tracks(withMediaType: .video).first,
            let frontVideoTrack = frontAsset.tracks(withMediaType: .video).first,
            let compBackTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
            let compFrontTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        else {
            completion(.failure(MergeError.trackCreationFailed))
            return
        }

        let duration = min(backAsset.duration, frontAsset.duration)
        let range = CMTimeRange(start: .zero, duration: duration)

        do {
            try compBackTrack.insertTimeRange(range, of: backVideoTrack, at: .zero)
            try compFrontTrack.insertTimeRange(range, of: frontVideoTrack, at: .zero)
        } catch {
            completion(.failure(error))
            return
        }

        if let backAudioTrack = backAsset.tracks(withMediaType: .audio).first,
           let compAudioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try? compAudioTrack.insertTimeRange(range, of: backAudioTrack, at: .zero)
        }

        // Orientation của mỗi track phải áp preferredTransform riêng
        // (front/back camera có preferredTransform khác nhau).
        let backPreferred = backVideoTrack.preferredTransform
        let backOrientedSize = backVideoTrack.naturalSize.applying(backPreferred)
        let renderSize = CGSize(width: abs(backOrientedSize.width), height: abs(backOrientedSize.height))

        let backLayerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: compBackTrack)
        backLayerInstruction.setTransform(backPreferred, at: .zero)

        let pipSize = CGSize(width: renderSize.width * 0.3, height: renderSize.height * 0.3)
        let pipOrigin = CGPoint(x: renderSize.width - pipSize.width - 24, y: 24)

        let frontPreferred = frontVideoTrack.preferredTransform
        let frontOrientedSize = frontVideoTrack.naturalSize.applying(frontPreferred)
        let normalizedFrontSize = CGSize(width: abs(frontOrientedSize.width), height: abs(frontOrientedSize.height))
        let scaleX = pipSize.width / normalizedFrontSize.width
        let scaleY = pipSize.height / normalizedFrontSize.height

        let frontTransform = frontPreferred
            .concatenating(CGAffineTransform(scaleX: scaleX, y: scaleY))
            .concatenating(CGAffineTransform(translationX: pipOrigin.x, y: pipOrigin.y))

        let frontLayerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: compFrontTrack)
        frontLayerInstruction.setTransform(frontTransform, at: .zero)

        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = range
        // Track vẽ trước (frontLayerInstruction) nằm trên track vẽ sau.
        instruction.layerInstructions = [frontLayerInstruction, backLayerInstruction]

        let videoComposition = AVMutableVideoComposition()
        videoComposition.instructions = [instruction]
        videoComposition.renderSize = renderSize
        videoComposition.frameDuration = CMTime(value: 1, timescale: 30)

        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            completion(.failure(MergeError.exportFailed))
            return
        }
        export.outputURL = outputURL
        export.outputFileType = .mov
        export.videoComposition = videoComposition

        export.exportAsynchronously {
            if export.status == .completed {
                completion(.success(outputURL))
            } else {
                completion(.failure(export.error ?? MergeError.exportFailed))
            }
        }
    }
}
