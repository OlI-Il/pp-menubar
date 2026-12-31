import Darwin
import Foundation
import ImageIO

@main
enum StageSprites {
    static func main() {
        let arguments = CommandLine.arguments
        if arguments.count == 4, arguments[1] == "--publish" {
            publish(arguments[2], to: arguments[3])
            return
        }

        do {
            try stage()
        } catch {
            FileHandle.standardError.write(Data(("Sprite staging failed: " + error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }

    private static func publish(_ staged: String, to destination: String) {
        guard renamex_np(staged, destination, UInt32(RENAME_EXCL)) == 0
                || (errno == EEXIST && renamex_np(staged, destination, UInt32(RENAME_SWAP)) == 0) else {
            let reason = String(cString: strerror(errno))
            FileHandle.standardError.write(Data("Bundle publication failed: \(reason)\n".utf8))
            exit(1)
        }
    }

    private static func stage() throws {
        let arguments = CommandLine.arguments
        guard arguments.count == 3 else { throw InvalidAssets("Usage: stage-sprites SOURCE DESTINATION") }
        let source = URL(fileURLWithPath: arguments[1], isDirectory: true)
        let destination = URL(fileURLWithPath: arguments[2], isDirectory: true)
        let files = FileManager.default
        let paths = try files.subpathsOfDirectory(atPath: source.path)
        var byName: [String: URL] = [:]

        for path in paths.sorted() where path.hasSuffix("@2x.png") {
            let url = source.appendingPathComponent(path)
            let name = url.lastPathComponent
            guard byName.updateValue(url, forKey: name) == nil else {
                throw InvalidAssets("Duplicate sprite basename: \(name)")
            }
        }

        let names = SpriteAssets.names.flatMap { ["\($0)@2x.png", "mono_\($0)@2x.png"] }
        guard Set(names).count == names.count else { throw InvalidAssets("Duplicate name in sprite registry") }
        let validated = try names.map { name in
            guard let url = byName[name] else { throw InvalidAssets("Missing sprite: \(name)") }
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  CGImageSourceGetType(source) as String? == "public.png",
                  CGImageSourceCreateImageAtIndex(source, 0, [
                      kCGImageSourceShouldCacheImmediately: true
                  ] as CFDictionary) != nil,
                  CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else {
                throw InvalidAssets("Cannot decode sprite: \(name)")
            }
            return url
        }
        for url in validated {
            try files.copyItem(at: url, to: destination.appendingPathComponent(url.lastPathComponent))
        }
    }

    private struct InvalidAssets: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
