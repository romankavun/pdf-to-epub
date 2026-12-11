import Foundation

extension ConversionModel {
    /// The temporary folder for files that become the project's, made once
    /// per conversion.
    func makeStagingFolder() throws -> URL {
        if let stagingFolder {
            return stagingFolder
        }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("PDFToEPUB-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        stagingFolder = folder
        return folder
    }

    /// Where scanned pages are prepared: inside the staging folder,
    /// apart from pages drawn from a PDF, which have the same names.
    func makePreparedFolder() throws -> URL {
        let folder = try makeStagingFolder().appendingPathComponent("prepared", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    func discardStaging() {
        guard let stagingFolder else { return }
        try? FileManager.default.removeItem(at: stagingFolder)
        self.stagingFolder = nil
    }
}
