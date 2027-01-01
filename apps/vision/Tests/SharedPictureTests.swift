import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import BBVision

@MainActor
struct SharedPictureTests {
    /// 48 by 32 and to be turned by a right angle, with a place it was taken at.
    private static let original = """
        AAAAJGZ0eXBoZWljAAAAAG1pZjFNaVBybWlhZk1pSEJoZWljAAABw21ldGEAAAAAAAAAIWhkbHIAAAAAAAAA\
        AHBpY3QAAAAAAAAAAAAAAAAAAAAAJGRpbmYAAAAcZHJlZgAAAAAAAAABAAAADHVybCAAAAABAAAADnBpdG0A\
        AAAAAAEAAAA4aWluZgAAAAAAAgAAABVpbmZlAgAAAAABAABodmMxAAAAABVpbmZlAgAAAQACAABFeGlmAAAA\
        ABppcmVmAAAAAAAAAA5jZHNjAAIAAQABAAAA5mlwcnAAAADFaXBjbwAAABNjb2xybmNseAACAAIABoAAAAAM\
        Y2xsaQDLAEAAAAAUaXNwZQAAAAAAAAAwAAAAIAAAAAlpcm90AwAAABBwaXhpAAAAAAMICAgAAABxaHZjQwED\
        cAAAALAAAAAAAB7wAPz9+PgAAAsDoAABABdAAQwB//8DcAAAAwCwAAADAAADAB5wJKEAAQAjQgEBA3AAAAMA\
        sAAAAwAAAwAeoBQgQcHMI4h7kWVTcCAgYAiiAAEACUQBwGFyyERTZAAAABlpcG1hAAAAAAAAAAEAAQaBAgMF\
        hoQAAAAsaWxvYwAAAABEAAACAAEAAAABAAACXQAAAEkAAgAAAAEAAAH3AAAAZgAAAAFtZGF0AAAAAAAAAL8A\
        AAAGRXhpZgAATU0AKgAAAAgAAgESAAMAAAABAAYAAIglAAQAAAABAAAAJgAAAAAAAgABAAIAAAACTgAAAAAC\
        AAUAAAADAAAARAAAAAAAAAABAAAAAQAAAB4AAAABAAAAAAAAAGQAAABFKAGvo1kqldf/rwP/62dZewUL9CX8\
        T5Hl7ZfxOv//3rq8xH5y9/+Up//5E/+/ApGP6oA6OlhjnmPLw3y+/40J7RI3yi5g\

        """

    private func properties(_ data: Data) throws -> [CFString: Any] {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        return try #require(
            CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }

    @Test func convertsOnlyWhatOthersCannotOpen() {
        for type in [UTType.heic, .heif, .tiff, .bmp, .image] { #expect(SharedPicture.isNeeded(for: type)) }
        for type in [UTType.jpeg, .png, .gif, .webP, .svg, .pdf, .data] {
            #expect(!SharedPicture.isNeeded(for: type))
        }
    }

    @Test func namesAPictureByWhatItIsNow() {
        #expect(SharedPicture.name("IMG_1.HEIC", for: .jpeg) == "IMG_1.jpeg")
        #expect(SharedPicture.name("IMG_1", for: .jpeg) == "IMG_1.jpeg")
        #expect(SharedPicture.name("beach.jpg", for: .jpeg) == "beach.jpg")
        #expect(SharedPicture.name("v1.2", for: .png) == "v1.2.png")
        #expect(SharedPicture.name(nil, for: .png) == "Image.png")
        #expect(SharedPicture.name(nil, for: .pdf) == "File.pdf")
    }

    /// What a Mac shares from a screenshot's window: no format, but an archive with a picture in it.
    @Test func opensAPictureInAnArchive() async throws {
        #expect(SharedPicture.best(of: [.image, .tiff, .pdf]) == .tiff)
        #expect(SharedItems.kind(of: [.image, .tiff]) == .file(.tiff))
        #expect(SharedItems.kind(of: [.image]) == .file(.image))

        let original = try #require(Data(base64Encoded: Self.original))
        let objects: [Any] = ["$null", ["NSImageFlags": 1], Data("a colour profile".utf8), original]
        let archive = try PropertyListSerialization.data(
            fromPropertyList: ["$archiver": "NSKeyedArchiver", "$objects": objects], format: .binary, options: 0)
        let shared = NSItemProvider()
        shared.registerDataRepresentation(for: .image, visibility: .all) { done in
            done(archive, nil)
            return nil
        }
        let file = try await shared.file(of: .image)
        #expect(file.type == "image/jpeg" && file.name == "Image.jpeg")
        #expect(try properties(file.data)[kCGImagePropertyPixelHeight] as? Int == 48)
    }

    @Test func turnsAPictureUprightAndLeavesItsPlaceBehind() async throws {
        let original = try #require(Data(base64Encoded: Self.original))
        #expect(try properties(original)[kCGImagePropertyGPSDictionary] != nil)
        let picture = try #require(await SharedPicture.converting(original))
        #expect(picture.type == .jpeg && picture.ending == "jpeg")
        let properties = try properties(picture.data)
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == 32)
        #expect(properties[kCGImagePropertyPixelHeight] as? Int == 48)
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
        #expect(await SharedPicture.converting(Data("no picture".utf8)) == nil)
    }

    @Test func convertsWhatThePageUploads() async throws {
        // The first picture read on a busy Mac may fail, and then the page keeps the original.
        _ = await SharedPicture.converting(try #require(Data(base64Encoded: Self.original)))
        let page = try await ScriptedPage(
            "", earlier: "window.sent = []; window.fetch = async (...call) => { sent.push(call); };",
            scripts: "pictures")
        try await page.run(
            """
            const bytes = Uint8Array.from(atob("\(Self.original)"), (c) => c.charCodeAt(0));
            const upload = (file) => {
              const body = new FormData();
              body.set("prompt", "words");
              body.set("file", file);
              return fetch("/upload", { method: "POST", body });
            };
            window.result = "";
            (async () => {
              await upload(new File([bytes], "IMG_1.HEIC", { type: "image/heic" }));
              await upload(new File([bytes], "IMG_2.heic", { type: "" }));
              await upload(new File(["?"], "broken.heic", { type: "image/heic" }));
              await upload(new File(["words"], "a.txt", { type: "text/plain" }));
              const query = new URLSearchParams({ of: "a b", name: "IMG_3.heic", mime: "image/heic" });
              const body = new File([bytes], "IMG_3.heic", { type: "image/heic" });
              await fetch(`${location.origin}/raw?${query}`, { method: "PUT", body });
              await fetch("/other");
              window.result = sent.map(([address, options]) => {
                if (options?.body instanceof File)
                  return [options.method, new URL(address).search, options.body.type].join(" ");
                const file = options?.body.get("file");
                return file
                  ? [options.method, options.body.get("prompt"), file.name, file.type].join(" ")
                  : address;
              }).join("|");
            })();
            """)
        var result: String? = ""
        _ = try await soon {
            result = try await page.run("")
            return result?.isEmpty == false
        }
        #expect(
            result == [
                "POST words IMG_1.jpeg image/jpeg", "POST words IMG_2.jpeg image/jpeg",
                "POST words broken.heic image/heic", "POST words a.txt text/plain",
                "PUT ?of=a+b&name=IMG_3.jpeg&mime=image%2Fjpeg image/jpeg", "/other",
            ].joined(separator: "|"))
    }
}
