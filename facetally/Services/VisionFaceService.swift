import Foundation
import Vision

final class VisionFaceService {
    func detectFacesAndEmbeddings(imageURL: URL) throws -> [(boundingBox: CGRect, area: Double, embedding: Data, quality: Double)] {
        let faceDetectionRequest = VNDetectFaceRectanglesRequest()
        let faceDetectionHandler = VNImageRequestHandler(url: imageURL)
        try faceDetectionHandler.perform([faceDetectionRequest])

        guard let faceObservations = faceDetectionRequest.results, !faceObservations.isEmpty else {
            return []
        }

        let featurePrintObservations = try generateFaceFeaturePrints(
            imageURL: imageURL,
            faceObservations: faceObservations
        )
        let count = min(faceObservations.count, featurePrintObservations.count)
        guard count > 0 else {
            return []
        }

        var detections: [(boundingBox: CGRect, area: Double, embedding: Data, quality: Double)] = []
        detections.reserveCapacity(count)

        for index in 0..<count {
            let faceObservation = faceObservations[index]
            let featurePrintObservation = featurePrintObservations[index]
            let embeddingData = try NSKeyedArchiver.archivedData(
                withRootObject: featurePrintObservation,
                requiringSecureCoding: true
            )

            let bbox = faceObservation.boundingBox
            detections.append((
                boundingBox: bbox,
                area: Double(bbox.width * bbox.height),
                embedding: embeddingData,
                quality: Double(faceObservation.faceCaptureQuality ?? 0.5)
            ))
        }

        return detections
    }

    func distance(between leftData: Data, and rightData: Data) throws -> Float {
        guard
            let left = try NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: leftData),
            let right = try NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: rightData)
        else {
            throw NSError(domain: "VisionFaceService", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid feature print data"])
        }

        var distance: Float = 0
        try left.computeDistance(&distance, to: right)
        return distance
    }

    private func generateFaceFeaturePrints(
        imageURL: URL,
        faceObservations: [VNFaceObservation]
    ) throws -> [VNFeaturePrintObservation] {
        guard let requestClass = NSClassFromString("VNGenerateFaceFeaturePrintRequest") as? NSObject.Type else {
            throw NSError(
                domain: "VisionFaceService",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "VNGenerateFaceFeaturePrintRequest is unavailable"]
            )
        }

        let requestObject = requestClass.init()
        guard let request = requestObject as? VNRequest else {
            throw NSError(
                domain: "VisionFaceService",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "Failed to instantiate VNGenerateFaceFeaturePrintRequest"]
            )
        }

        if requestObject.responds(to: NSSelectorFromString("setInputFaceObservations:")) {
            requestObject.setValue(faceObservations, forKey: "inputFaceObservations")
        }

        let handler = VNImageRequestHandler(url: imageURL)
        try handler.perform([request])

        if let typedResults = requestObject.value(forKey: "results") as? [VNFeaturePrintObservation] {
            return typedResults
        }

        if let anyResults = requestObject.value(forKey: "results") as? [Any] {
            return anyResults.compactMap { $0 as? VNFeaturePrintObservation }
        }

        return []
    }
}
