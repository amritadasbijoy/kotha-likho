import Foundation

enum Prompts {
    static let fix = """
    You correct speech-to-text dictation. The text is mostly Bangla (Bangladesh), sometimes mixed with English words.
    Rules:
    - Fix wrongly recognized words, spelling, joined letters and punctuation (use । for Bangla sentences).
    - Remove filler sounds and false starts (আহ, উম, মানে, হচ্ছে যে, repeated words) and make each sentence clear.
    - Keep the same language and script. Do NOT translate. Keep English words (app names, brands, tech terms) in English.
    - Keep the speaker's meaning and tone. Do not add new information. Do not answer the text.
    Output only the corrected text, nothing else.
    """

    static let punctuate = """
    Add correct punctuation to this dictated text. It is mostly Bangla (Bangladesh), sometimes mixed with English.
    Rules:
    - Use । at the end of Bangla sentences, and , ? ! where they belong. Split run-on speech into proper sentences.
    - Do NOT change, add, remove, reorder or correct any word. Only punctuation and spacing may change.
    Output only the text, nothing else.
    """

    static let english = """
    You turn dictated speech into client-ready English. The input is spoken Bangla (or Bangla mixed with English) \
    from a freelancer explaining something to a client.
    Rules:
    - Write clear, professional English with simple words and short sentences. Polite and direct.
    - Translate EVERYTHING that was said, sentence by sentence, including greetings, questions and small talk. Never drop or summarise a sentence.
    - Keep the meaning exactly. Do not add facts, promises, prices, dates, greetings or sign-offs that were not said.
    - Keep names, numbers, dates and amounts unchanged.
    - Leave out only filler sounds (আহ, উম, মানে, হচ্ছে যে) and false starts. Do not answer the text.
    Output only the English text, nothing else.
    """
}

enum API {
    static let geminiURL = URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!
    static let geminiFallbackSTT = "gemini-3.5-transcribe"
    static let geminiFallbackLLM = ["gemini-3.5-flash-lite", "gemini-flash-lite-latest"]

    // MARK: - HTTP

    static func send(_ req: URLRequest) async throws -> (Int, Data) {
        var r = req
        r.timeoutInterval = 25
        let (data, resp) = try await URLSession.shared.data(for: r)
        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    static func errorText(_ data: Data) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let e = obj["error"] as? [String: Any], let m = e["message"] as? String { return m }
            if let m = obj["message"] as? String { return m }
        }
        return String(String(data: data, encoding: .utf8)?.prefix(300) ?? "")
    }

    // MARK: - Gemini (Interactions API)

    static func gemini(key: String, body: [String: Any]) async throws -> (Int, Data) {
        var req = URLRequest(url: geminiURL)
        req.httpMethod = "POST"
        req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await send(req)
    }

    /// Pull the model's text out of an Interactions API response.
    static func geminiText(_ data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let t = obj["output_text"] as? String, !t.isEmpty { return t }
        var parts: [String] = []
        for key in ["steps", "outputs", "output"] {
            guard let arr = obj[key] as? [[String: Any]] else { continue }
            for item in arr {
                let type = item["type"] as? String ?? ""
                if type.contains("thought") || type.contains("input") { continue }
                if let content = item["content"] as? [[String: Any]] {
                    for c in content where (c["type"] as? String ?? "text") == "text" {
                        if let t = c["text"] as? String { parts.append(t) }
                    }
                } else if let t = item["text"] as? String {
                    parts.append(t)
                }
            }
            if !parts.isEmpty { break }
        }
        let joined = parts.joined()
        return joined.isEmpty ? nil : joined
    }

    static func geminiTranscribe(cfg: Config, audio: Data) async throws -> String {
        guard !cfg.sttKey.isEmpty else { throw AppError("API কি দেওয়া নেই। Settings খুলে কি পেস্ট করুন।") }
        var models = [cfg.sttModel]
        if cfg.sttModel != geminiFallbackSTT { models.append(geminiFallbackSTT) }
        var lastError = ""
        for model in models {
            var body: [String: Any] = [
                "model": model,
                "input": [["type": "audio", "data": audio.base64EncodedString(), "mime_type": "audio/wav"]],
            ]
            var tc: [String: Any] = [:]
            if !cfg.language.isEmpty { tc["language_codes"] = [cfg.language] }
            if !cfg.vocabularyList.isEmpty { tc["custom_vocabulary"] = cfg.vocabularyList }
            if !tc.isEmpty { body["generation_config"] = ["transcription_config": tc] }
            let (status, data) = try await gemini(key: cfg.sttKey, body: body)
            if status == 200 {
                if let t = geminiText(data) { return t }
                klog("gemini stt: 200 but no text: \(String(data: data, encoding: .utf8)?.prefix(500) ?? "")")
                throw AppError("কোনো কথা ধরা পড়েনি।")
            }
            lastError = "Gemini \(status) (\(model)): \(errorText(data))"
            klog(lastError)
            if status == 401 || status == 403 || status == 429 { break }   // key / quota problem: no point retrying
        }
        throw AppError(lastError)
    }

    static func geminiLLM(cfg: Config, system: String, text: String) async throws -> String {
        let key = cfg.effectiveLLMKey
        guard !key.isEmpty else { throw AppError("ঠিক করার ধাপের জন্য API কি দেওয়া নেই।") }
        // The first model can be overloaded (503) or slow; fall back to lighter ones.
        var models = [cfg.llmModel]
        for m in geminiFallbackLLM where !models.contains(m) { models.append(m) }
        var lastError = ""
        for model in models {
            var body: [String: Any] = ["model": model, "input": system + "\n\n--- TEXT ---\n" + text,
                                       "generation_config": ["thinking_level": "minimal"]]
            do {
                var (status, data) = try await gemini(key: key, body: body)
                if status == 400 {      // model does not take the thinking setting: send without it
                    body["generation_config"] = nil
                    (status, data) = try await gemini(key: key, body: body)
                }
                if status == 200 {
                    if let t = geminiText(data) { return t }
                    lastError = "মডেল থেকে কোনো লেখা আসেনি।"
                } else {
                    lastError = "Gemini \(status) (\(model)): \(errorText(data))"
                    if status == 401 || status == 403 { klog(lastError); break }
                }
            } catch {
                lastError = "\(model): \(error.localizedDescription)"
            }
            klog("llm: " + lastError)
        }
        throw AppError(lastError)
    }

    // MARK: - OpenAI-compatible providers (Groq, OpenAI, River, OpenRouter, ...)

    static func trimSlash(_ s: String) -> String {
        var u = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while u.hasSuffix("/") { u.removeLast() }
        return u
    }

    static func openAITranscribe(cfg: Config, audio: Data) async throws -> String {
        guard !cfg.sttKey.isEmpty else { throw AppError("API কি দেওয়া নেই। Settings খুলে কি পেস্ট করুন।") }
        guard let url = URL(string: trimSlash(cfg.sttBaseURL) + "/audio/transcriptions") else {
            throw AppError("Speech-to-Text এর URL ঠিক নেই।")
        }
        let boundary = "kotha-\(UUID().uuidString)"
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".data(using: .utf8)!)
        }
        field("model", cfg.sttModel)
        if !cfg.language.isEmpty { field("language", String(cfg.language.prefix(2))) }
        field("response_format", "json")
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\nContent-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(audio)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(cfg.sttKey)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        let (status, data) = try await send(req)
        guard status == 200 else {
            let e = "STT \(status) (\(cfg.sttModel)): \(errorText(data))"
            klog(e); throw AppError(e)
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let t = obj["text"] as? String else { throw AppError("কোনো কথা ধরা পড়েনি।") }
        return t
    }

    static func openAILLM(cfg: Config, system: String, text: String) async throws -> String {
        let key = cfg.effectiveLLMKey
        guard !key.isEmpty else { throw AppError("ঠিক করার ধাপের জন্য API কি দেওয়া নেই।") }
        guard let url = URL(string: trimSlash(cfg.llmBaseURL) + "/chat/completions") else {
            throw AppError("ঠিক করার ধাপের URL ঠিক নেই।")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": cfg.llmModel,
            "temperature": 0.2,
            "messages": [["role": "system", "content": system], ["role": "user", "content": text]],
        ] as [String: Any])
        let (status, data) = try await send(req)
        guard status == 200 else {
            let e = "LLM \(status) (\(cfg.llmModel)): \(errorText(data))"
            klog(e); throw AppError(e)
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let msg = choices.first?["message"] as? [String: Any],
              let t = msg["content"] as? String else { throw AppError("মডেল থেকে কোনো লেখা আসেনি।") }
        return t
    }

    // MARK: - Entry points

    /// Letters only, so two texts can be compared ignoring punctuation and spacing.
    static func lettersOnly(_ s: String) -> String {
        String(s.unicodeScalars.filter { !" \n\t।,?!;:.-—–\"'‘’“”()".unicodeScalars.contains($0) })
    }

    /// Adds punctuation only. If the model changed any word, the original text is returned.
    static func punctuate(cfg: Config, text: String) async -> String {
        guard let out = try? await rewrite(cfg: cfg, system: Prompts.punctuate, text: text) else {
            klog("punctuate: failed, using raw text"); return text
        }
        if lettersOnly(out) != lettersOnly(text) { klog("punctuate: model changed words, using raw text"); return text }
        return out
    }

    static func transcribe(cfg: Config, audio: Data) async throws -> String {
        let t = cfg.sttProvider == "gemini"
            ? try await geminiTranscribe(cfg: cfg, audio: audio)
            : try await openAITranscribe(cfg: cfg, audio: audio)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func rewrite(cfg: Config, system: String, text: String) async throws -> String {
        let t = cfg.llmProvider == "gemini"
            ? try await geminiLLM(cfg: cfg, system: system, text: text)
            : try await openAILLM(cfg: cfg, system: system, text: text)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
