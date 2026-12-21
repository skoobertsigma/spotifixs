// The DJ's brain on the iPhone itself, for MixDJClaude.m (MixDJOnDevice.h declares it for ObjC): Apple
// Intelligence's language model, iOS 26, on the iPhones that have it. It writes the single pick with its line and
// the DJ of a mood; the prompts, the schemas and the checks on the answer stay in ObjC, shared with Claude. Nothing
// leaves the phone. Built the way OnDeviceTranslation.swift is, which the release build already compiles.
import Foundation
import FoundationModels
import os

@objc(SGMixDJOnDevice)
public final class SGMixDJOnDevice: NSObject {
    private static let log = Logger(subsystem: "spotifyglass", category: "dj")
    // The iOS 26 model's context, for the instructions, the prompt, the schema and the answer together. The prompt is
    // measured in characters, at fewer a token than English averages, so the guess errs long.
    private static let contextTokens = 4096
    private static let charactersPerToken = 3.0

    // A field of the answer: the flat objects MixDJClaude.m's schemas describe (strings, numbers, and arrays of them).
    private enum Kind {
        case string, integer, number, boolean
        case strings(Int, Int)
        case integers(Int, Int)
    }

    private struct Field {
        let name: String
        let kind: Kind
    }

    private static func finish(_ done: @escaping (NSDictionary?, String?) -> Void, _ answer: NSDictionary?, _ error: String?) {
        DispatchQueue.main.async { done(answer, error) }
    }

    @available(iOS 26.0, *)
    private static var model: SystemLanguageModel {
        // Song titles are often explicit, and the lines echo the songs: the guardrails lyrics translation uses.
        SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)
    }

    // nil when the model can answer; else why not, short, for the settings row and the log.
    @objc public static var unavailableReason: String? {
        guard #available(iOS 26.0, *) else { return "Needs iOS 26" }
        let availability = model.availability
        if availability == .available { return nil }
        if case .unavailable(.deviceNotEligible) = availability { return "This iPhone has no Apple Intelligence" }
        if case .unavailable(.appleIntelligenceNotEnabled) = availability { return "Apple Intelligence is off in Settings" }
        if case .unavailable(.modelNotReady) = availability { return "Apple Intelligence is still getting ready" }
        return "Apple Intelligence is unavailable"
    }

    // Loads the model ahead of the first request, as the DJ is switched on.
    @objc public static func prewarm() {
        guard #available(iOS 26.0, *), unavailableReason == nil else { return }
        LanguageModelSession(model: model, instructions: "You are the DJ of a personal music app.").prewarm()
    }

    // The fields of a JSON schema MixDJClaude.m builds, in its `required` order (the order the model writes them in),
    // or nil for a shape this does not take. An array's minItems and maxItems hold its length.
    private static func fieldsOf(_ schema: NSDictionary) -> [Field]? {
        guard schema["type"] as? String == "object", let properties = schema["properties"] as? [String: Any] else { return nil }
        let required = (schema["required"] as? [String]) ?? []
        let order = required + properties.keys.filter { !required.contains($0) }.sorted()
        var fields: [Field] = []
        for name in order {
            guard let property = properties[name] as? [String: Any], let type = property["type"] as? String else { return nil }
            switch type {
            case "string": fields.append(Field(name: name, kind: .string))
            case "integer": fields.append(Field(name: name, kind: .integer))
            case "number": fields.append(Field(name: name, kind: .number))
            case "boolean": fields.append(Field(name: name, kind: .boolean))
            case "array":
                guard let items = property["items"] as? [String: Any], let itemType = items["type"] as? String else { return nil }
                let least = (property["minItems"] as? NSNumber)?.intValue ?? 0
                let most = (property["maxItems"] as? NSNumber)?.intValue ?? 16
                if itemType == "string" {
                    fields.append(Field(name: name, kind: .strings(least, max(least, most))))
                } else if itemType == "integer" {
                    fields.append(Field(name: name, kind: .integers(least, max(least, most))))
                } else {
                    return nil
                }
            default:
                return nil
            }
        }
        return fields.isEmpty ? nil : fields
    }

    @available(iOS 26.0, *)
    private static func schemaOf(_ kind: Kind) -> DynamicGenerationSchema {
        switch kind {
        case .string: return DynamicGenerationSchema(type: String.self)
        case .integer: return DynamicGenerationSchema(type: Int.self)
        case .number: return DynamicGenerationSchema(type: Double.self)
        case .boolean: return DynamicGenerationSchema(type: Bool.self)
        case let .strings(least, most):
            return DynamicGenerationSchema(arrayOf: DynamicGenerationSchema(type: String.self), minimumElements: least, maximumElements: most)
        case let .integers(least, most):
            return DynamicGenerationSchema(arrayOf: DynamicGenerationSchema(type: Int.self), minimumElements: least, maximumElements: most)
        }
    }

    // The answer held to `schema` (a flat JSON schema, as for Claude), as a dictionary of the same fields, or nil and
    // why not. The reason starts with what kind of failure it is, for MixDJClaude.m: "declined" (a guardrail or a
    // refusal), "too long" (over the context, measured before sending or told by the model), "rate limited" (the
    // system's limit on a background app), "busy" (another request of the app's at once), "unavailable" or "failed".
    // `done` on main.
    @objc(respondWithInstructions:prompt:schema:maxTokens:done:)
    public static func respond(instructions: String, prompt: String, schema: NSDictionary, maxTokens: Int,
                               done: @escaping (NSDictionary?, String?) -> Void) {
        guard #available(iOS 26.0, *) else { return finish(done, nil, "unavailable: needs iOS 26") }
        if let reason = unavailableReason { return finish(done, nil, "unavailable: \(reason)") }
        guard let fields = fieldsOf(schema) else { return finish(done, nil, "failed: an answer shape the iPhone's model can't take") }
        let estimate = Int(Double(instructions.count + prompt.count) / charactersPerToken) + maxTokens + 40 * fields.count
        if estimate > contextTokens - 128 { return finish(done, nil, "too long: about \(estimate) tokens of \(contextTokens)") }
        Task {
            let started = Date()
            do {
                let session = LanguageModelSession(model: model, instructions: "\(instructions)")
                let options = GenerationOptions(sampling: .greedy, maximumResponseTokens: maxTokens)
                var answer: [String: Any] = [:]
                // A schema of named fields only where OnDeviceTranslation.swift builds one (26.4), so this compiles with
                // what the release build is known to take; before it, the answer is asked for as JSON and read here, and
                // MixDJClaude.m's checks hold it to the schema either way.
                if #available(iOS 26.4, *) {
                    let root = DynamicGenerationSchema(name: "Answer", properties: fields.map {
                        DynamicGenerationSchema.Property(name: $0.name, schema: schemaOf($0.kind))
                    })
                    let content = try await session.respond(to: prompt, schema: try GenerationSchema(root: root, dependencies: []), options: options).content
                    for field in fields {
                        switch field.kind {
                        case .string: answer[field.name] = try content.value(String.self, forProperty: field.name)
                        case .integer: answer[field.name] = try content.value(Int.self, forProperty: field.name)
                        case .number: answer[field.name] = try content.value(Double.self, forProperty: field.name)
                        case .boolean: answer[field.name] = try content.value(Bool.self, forProperty: field.name)
                        case .strings: answer[field.name] = try content.value([String].self, forProperty: field.name)
                        case .integers: answer[field.name] = try content.value([Int].self, forProperty: field.name)
                        }
                    }
                } else {
                    let keys = fields.map { "\"\($0.name)\"" }.joined(separator: ", ")
                    let text = try await session.respond(to: prompt + "\n\nAnswer with one JSON object only, with the keys \(keys).",
                                                         options: options).content
                    guard let open = text.firstIndex(of: "{"), let close = text.lastIndex(of: "}"), open < close,
                          let data = String(text[open...close]).data(using: .utf8),
                          let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                        return finish(done, nil, "failed: the answer was not JSON")
                    }
                    answer = object
                }
                log.notice("dj: answered in \(Date().timeIntervalSince(started), format: .fixed(precision: 1)) s")
                finish(done, answer as NSDictionary, nil)
            } catch {
                log.error("dj: failed after \(Date().timeIntervalSince(started), format: .fixed(precision: 1)) s: \(String(describing: error), privacy: .public)")
                finish(done, nil, problem(error))
            }
        }
    }

    // iOS 27 throws LanguageModelError, iOS 26 the session's GenerationError; the first is only in the iOS 27 SDK
    // (Swift 6.4), as in OnDeviceTranslation.swift. Rate limiting and requests at once are told by the error's own
    // description, so no case newer than the build's SDK is named.
    @available(iOS 26.0, *)
    private static func problem(_ error: Error) -> String {
        let described = String(describing: error)
        #if compiler(>=6.4)
        if #available(iOS 27.0, *), let error = error as? LanguageModelError {
            switch error {
            case .guardrailViolation, .refusal: return "declined: Apple Intelligence declined"
            case .contextSizeExceeded: return "too long: over the model's context"
            default: break
            }
        }
        #endif
        if let error = error as? LanguageModelSession.GenerationError {
            switch error {
            case .guardrailViolation, .refusal: return "declined: Apple Intelligence declined"
            case .exceededContextWindowSize: return "too long: over the model's context"
            default: break
            }
        }
        let lowered = described.lowercased()
        if lowered.contains("ratelimited") || lowered.contains("rate limit") { return "rate limited: the system's limit for an app in the background" }
        if lowered.contains("concurrentrequests") { return "busy: another request was under way" }
        return "failed: \(error.localizedDescription)"
    }
}
