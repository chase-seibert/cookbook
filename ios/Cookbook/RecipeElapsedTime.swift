import Foundation

enum PaprikaElapsedTime {
    static func parse(_ raw: String) -> Int? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !value.isEmpty else { return nil }
        if let numeric = Int(value), RecipeElapsedTimeEstimator.isValid(numeric) { return numeric }
        let pattern = #"(\d+(?:\.\d+)?)\s*(days?|d|hours?|hrs?|h|minutes?|mins?|m)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = value as NSString
        let matches = regex.matches(in: value, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return nil }
        var total = 0.0
        for match in matches {
            guard let amountRange = Range(match.range(at: 1), in: value), let unitRange = Range(match.range(at: 2), in: value), let amount = Double(value[amountRange]) else { return nil }
            let unit = String(value[unitRange])
            let multiplier = unit.hasPrefix("d") ? 1_440.0 : (unit.hasPrefix("h") ? 60.0 : 1.0)
            total += amount * multiplier
        }
        let minutes = Int(total.rounded())
        return RecipeElapsedTimeEstimator.isValid(minutes) ? minutes : nil
    }
}

enum RecipeElapsedTimeEstimator {
    static let maximumMinutes = RecipeElapsedTimeRange.maximumMinutes // Long proofing and marinades are valid.

    static func isValid(_ minutes: Int) -> Bool { RecipeElapsedTimeRange.isValid(minutes) }

    static func estimate(title: String, introduction: String = "", ingredients: [String], instructions: [String], model: String, key: String) async throws -> Int {
        guard !key.isEmpty else { throw WebRecipeImportError.missingKey }
        let recipe = ["Recipe: \(title)", introduction, "Ingredients:\n\(ingredients.joined(separator: "\n"))", "Instructions:\n\(instructions.enumerated().map { "\($0 + 1). \($1)" }.joined(separator: "\n"))"].joined(separator: "\n\n")
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model,
            "store": false,
            "max_output_tokens": 120,
            "instructions": "Estimate total elapsed wall-clock minutes from starting the recipe through serving. Include required unattended cooking, cooling, resting, proofing, chilling, and marinating. Count overlapping activities only once. Do not simply sum step durations; infer reasonable hands-on prep and transitions from the complete recipe. Return null if the recipe lacks enough evidence for a defensible estimate. Never return zero.",
            "input": recipe,
            "text": ["format": ["type": "json_schema", "name": "recipe_elapsed_time", "strict": true, "schema": [
                "type": "object", "additionalProperties": false,
                "properties": ["totalTimeMinutes": ["type": ["integer", "null"]]],
                "required": ["totalTimeMinutes"]
            ]]]
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw WebRecipeImportError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"].flatMap { ($0 as? [String: Any])?["message"] as? String } ?? "Check the key, model, quota, and network connection."
            throw WebRecipeImportError.http(http.statusCode, detail)
        }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["status"] as? String == "completed",
              let output = root["output"] as? [[String: Any]],
              let text = output.lazy.filter({ $0["type"] as? String == "message" }).flatMap({ $0["content"] as? [[String: Any]] ?? [] }).first(where: { $0["type"] as? String == "output_text" })?["text"] as? String,
              let result = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { throw WebRecipeImportError.invalidResponse }
        guard let minutes = result["totalTimeMinutes"] as? Int, isValid(minutes) else { throw WebRecipeImportError.invalidRecipe }
        return minutes
    }
}
