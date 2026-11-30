// Prints the text Vision finds in each image: one "<path>\t<line>" per line.
// Usage: swift ocr.swift <png>...   (used by audit-shots.sh)
import Foundation
import Vision

for path in CommandLine.arguments.dropFirst() {
    let url = URL(fileURLWithPath: path)
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    request.minimumTextHeight = 0.004
    do {
        try VNImageRequestHandler(url: url).perform([request])
    } catch {
        FileHandle.standardError.write(Data("ocr failed for \(path): \(error)\n".utf8))
        exit(2)
    }
    for observation in request.results ?? [] {
        if let line = observation.topCandidates(1).first?.string {
            print("\(path)\t\(line)")
        }
    }
}
