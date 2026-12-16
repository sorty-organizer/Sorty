import XCTest
@testable import SortyAI
@testable import SortyCore
@testable import SortyLib

@MainActor
final class PersonaGeneratorTests: XCTestCase {
    func testDescriptionQualityAndGenerationLeakDetection() {
        for vague in ["idk", "I don't know", "organize files"] {
            XCTAssertFalse(PersonaGenerator.hasMeaningfulDescription(vague))
        }
        XCTAssertTrue(
            PersonaGenerator.hasMeaningfulDescription(
                "Keep each photo shoot together and separate RAW files from exports"
            )
        )
        XCTAssertTrue(
            PersonaGenerator.containsGenerationLeak(
                "We have a user description, so the user gave no description."
            )
        )
        XCTAssertFalse(
            PersonaGenerator.containsGenerationLeak(
                "Group confirmed photo shoots by capture date and keep RAW sidecars together."
            )
        )
    }

    func testStructuredJSONExtractionAndPersonaDecoding() throws {
        let personaWithReasoning = """
        We need to decide which folder rules fit the user.
        {"name":"Photo Desk","prompt":"Keep related shoots together, including braces such as {RAW}.","icon":"camera.fill","suggestions":{"organize":[],"organizeAndRename":[],"renameOnly":[]}}
        """
        let extracted = try XCTUnwrap(LLMJSONExtractor.lastObject(in: personaWithReasoning))
        XCTAssertFalse(extracted.contains("We need to decide"))
        XCTAssertTrue(extracted.contains("{RAW}"))

        let questionsWithPrefix = """
        I will identify the missing preferences.
        [{"id":"q1","text":"One?","options":["A","B","C"]}]
        """
        XCTAssertEqual(
            LLMJSONExtractor.firstArray(in: questionsWithPrefix),
            #"[{"id":"q1","text":"One?","options":["A","B","C"]}]"#
        )

        let missingSuggestions = #"{"name":"Release Desk","icon":"archivebox.fill","prompt":"Group release files by project code and version, preserve related assets together, and leave ambiguous files for review."}"#
        let incompleteSuggestions = #"{"name":"Release Desk","icon":"archivebox.fill","prompt":"Group release files by project code and version, preserve related assets together, and leave ambiguous files for review.","suggestions":{"organize":["Group releases by project."]}}"#
        for payload in [missingSuggestions, incompleteSuggestions] {
            let generated = try PersonaGenerator.decodeGeneratedPersona(from: payload)
            XCTAssertEqual(generated.name, "Release Desk")
            XCTAssertEqual(generated.icon, "archivebox.fill")
            XCTAssertEqual(generated.suggestions, PersonaInstructionSuggestions())
        }

        let polished = try PersonaGenerator.decodePolishedInstructions(from: """
        I will preserve the user's intent.
        {"prompt":"## Primary Grouping\\nGroup files by confirmed project code.\\n\\n## Ambiguous Files\\nLeave uncertain files for review."}
        """)
        XCTAssertTrue(polished.hasPrefix("## Primary Grouping"))
        XCTAssertTrue(polished.contains("## Ambiguous Files"))
        XCTAssertFalse(polished.contains("preserve the user's intent"))
    }

    func testClarificationQuestionCountBounds() throws {
        func json(count: Int) throws -> String {
            let questions = (1...count).map {
                HoningQuestion(id: "q\($0)", text: "Question \($0)?", options: ["A", "B", "C"])
            }
            return try XCTUnwrap(String(data: JSONEncoder().encode(questions), encoding: .utf8))
        }

        XCTAssertNil(PersonaHoningEngine.validatedQuestions(from: try json(count: 1)))
        XCTAssertEqual(PersonaHoningEngine.validatedQuestions(from: try json(count: 2))?.count, 2)
        XCTAssertEqual(PersonaHoningEngine.validatedQuestions(from: try json(count: 7))?.count, 7)
        XCTAssertNil(PersonaHoningEngine.validatedQuestions(from: try json(count: 8)))
    }

    func testLegacyCustomPersonaDecodingAndPlaceholderFiltering() throws {
        let original = CustomPersona(
            name: "Legacy Persona",
            icon: "folder.fill",
            description: "Saved before suggestions",
            promptModifier: "Keep projects together"
        )
        var legacyJSON = try XCTUnwrap(
            JSONSerialization.jsonObject(with: try JSONEncoder().encode(original)) as? [String: Any]
        )
        legacyJSON.removeValue(forKey: "instructionSuggestions")
        let decoded = try JSONDecoder().decode(
            CustomPersona.self,
            from: try JSONSerialization.data(withJSONObject: legacyJSON)
        )
        XCTAssertEqual(decoded.name, original.name)
        XCTAssertEqual(decoded.instructionSuggestions, PersonaInstructionSuggestions())

        let suggestions = PersonaInstructionSuggestions(
            organize: [
                "Group files by project and keep related documents together.",
                "Move files into [Project] folders."
            ],
            organizeAndRename: [
                "Group files by project and rename them using confirmed metadata.",
                "Rename files with [ProjectCode]_[Version].",
                "Rename files with {Client} and a confirmed date.",
                "Rename files with <Department> and document type."
            ]
        )
        XCTAssertEqual(
            suggestions.suggestions(for: .organize),
            ["Group files by project and keep related documents together."]
        )
        XCTAssertEqual(
            suggestions.suggestions(for: .organizeAndRename),
            ["Group files by project and rename them using confirmed metadata."]
        )
    }

    func testCodexArgumentsSchemaFastModeAndReasoning() throws {
        let outputURL = URL(fileURLWithPath: "/tmp/output.txt")
        let schemaURL = URL(fileURLWithPath: "/tmp/organization-schema.json")

        let plain = CodexSubscriptionClient.codexArguments(
            model: "gpt-test",
            outputURL: outputURL,
            schemaURL: nil,
            imageFiles: []
        )
        XCTAssertFalse(plain.contains("--output-schema"))

        let structured = CodexSubscriptionClient.codexArguments(
            model: "gpt-5.4-mini",
            outputURL: outputURL,
            schemaURL: schemaURL,
            imageFiles: [],
            fastMode: true,
            reasoningEffort: .medium
        )
        let schemaIndex = try XCTUnwrap(structured.firstIndex(of: "--output-schema"))
        XCTAssertEqual(structured[schemaIndex + 1], schemaURL.path)
        XCTAssertTrue(structured.contains("fast_mode"))
        XCTAssertTrue(structured.contains(#"service_tier="fast""#))
        XCTAssertFalse(structured.contains(#"service_tier="priority""#))
        XCTAssertTrue(structured.contains(#"model_reasoning_effort="medium""#))
    }

    func testOpenAIAndOpenRouterFastModeAndStructuredOutput() throws {
        var openAIOn: [String: Any] = [:]
        OpenAIClient.configureFastMode(in: &openAIOn, provider: .openAI, openAIFastMode: true)
        XCTAssertEqual(openAIOn["service_tier"] as? String, "fast")

        var openAIOff: [String: Any] = [:]
        OpenAIClient.configureFastMode(in: &openAIOff, provider: .openAI, openAIFastMode: false)
        XCTAssertNil(openAIOff["service_tier"])

        var openRouter: [String: Any] = [:]
        OpenAIClient.configureFastMode(in: &openRouter, provider: .openRouter, openRouterFastMode: true)
        XCTAssertEqual((openRouter["provider"] as? [String: Any])?["sort"] as? String, "throughput")

        var groq: [String: Any] = [:]
        OpenAIClient.configureFastMode(in: &groq, provider: .groq, openAIFastMode: true, openRouterFastMode: true)
        XCTAssertNil(groq["service_tier"])
        XCTAssertNil(groq["provider"])

        var structured: [String: Any] = ["temperature": AIConfig.organizationTemperature]
        OpenAIClient.configureTextGenerationOutput(
            in: &structured,
            provider: .openRouter,
            responseFormat: .jsonObject,
            reasoningEffort: .high
        )
        let reasoning = try XCTUnwrap(structured["reasoning"] as? [String: Any])
        XCTAssertEqual(reasoning["effort"] as? String, "high")
        XCTAssertEqual(reasoning["exclude"] as? Bool, true)
        XCTAssertNil(structured["temperature"])
        XCTAssertEqual((structured["response_format"] as? [String: Any])?["type"] as? String, "json_object")
        XCTAssertNotNil(structured["plugins"])

        var auto: [String: Any] = [:]
        OpenAIClient.configureTextGenerationOutput(in: &auto, provider: .openRouter, responseFormat: .jsonArray)
        XCTAssertNil(auto["reasoning"])
        XCTAssertNil(auto["response_format"])
    }
}
