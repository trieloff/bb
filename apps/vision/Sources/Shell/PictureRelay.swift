import WebKit

/// Converts the pictures the page is about to upload; see pictures.js. The page
/// sends an original as Base64, and keeps it if there's no answer.
final class PictureRelay: NSObject, WKScriptMessageHandlerWithReply {
    static let name = "bbPictures"

    func userContentController(
        _ controller: WKUserContentController, didReceive message: WKScriptMessage
    ) async -> (Any?, String?) {
        guard message.frameInfo.isMainFrame, let text = message.body as? String,
            let original = Data(base64Encoded: text),
            let picture = await SharedPicture.converting(original)
        else { return (nil, "That isn't a picture the app can read") }
        let answer = [
            "data": picture.data.base64EncodedString(), "ending": picture.ending,
            "type": picture.type.preferredMIMEType ?? "image/jpeg",
        ]
        return (answer, nil)
    }
}
