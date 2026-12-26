import Foundation

/// What any plugin's answer comes wrapped in.
enum PluginAnswer {
    private struct Envelope<Result: Decodable>: Decodable { let result: Result }

    static func result<Result: Decodable>(_ type: Result.Type, _ data: Data) throws -> Result {
        try JSONDecoder().decode(Envelope<Result>.self, from: data).result
    }
}
