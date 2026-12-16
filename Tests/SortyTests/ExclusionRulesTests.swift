import XCTest
@testable import SortyAI
@testable import SortyCore
@testable import SortyLib
@testable import SortyModels

final class ExclusionRulesTests: XCTestCase {
    var manager: ExclusionRulesManager!

    @MainActor
    override func setUp() async throws {
        manager = ExclusionRulesManager()
        for rule in manager.rules {
            manager.removeRule(rule)
        }
    }

    @MainActor
    func testRuleTypesNormalizationModifiersBlankPatternsAndLabelGeneration() throws {
        // Extension normalization, disabled rule, and auto-generated missing label.
        manager.addRule(ExclusionRule(type: .fileExtension, pattern: " .TMP "))
        manager.addRule(ExclusionRule(type: .fileExtension, pattern: "bak", isEnabled: false))
        manager.addRule(ExclusionRule(type: .fileName, pattern: "Secret", caseSensitive: true))
        manager.addRule(ExclusionRule(type: .folderName, pattern: "cache"))
        manager.addRule(ExclusionRule(type: .hiddenFiles))
        manager.addRule(ExclusionRule(type: .systemFiles))
        manager.addRule(ExclusionRule(type: .regex, pattern: #"^(?=.*(?:tax|passport)).*\.pdf$"#))

        XCTAssertTrue(manager.shouldExclude(FileItem(path: "/p/a.tmp", name: "a", extension: "tmp")))
        XCTAssertFalse(manager.shouldExclude(FileItem(path: "/p/b.txt", name: "b", extension: "txt")))
        XCTAssertFalse(manager.shouldExclude(FileItem(path: "/p/a.bak", name: "a", extension: "bak")))

        XCTAssertTrue(manager.shouldExclude(FileItem(path: "/p/MySecret.txt", name: "MySecret", extension: "txt")))
        XCTAssertFalse(manager.shouldExclude(FileItem(path: "/p/mysecret.txt", name: "mysecret", extension: "txt")))

        XCTAssertTrue(manager.shouldExclude(FileItem(path: "/Library/Cache/data.db", name: "data", extension: "db")))
        XCTAssertFalse(manager.shouldExclude(FileItem(path: "/Library/CacheBackup/data.db", name: "data", extension: "db")))

        XCTAssertTrue(manager.shouldExclude(FileItem(path: "/p/.env", name: ".env", extension: "")))
        XCTAssertTrue(manager.shouldExclude(FileItem(path: "/p/.DS_Store", name: ".DS_Store", extension: "")))

        XCTAssertTrue(manager.shouldExclude(FileItem(path: "/p/2026_tax.pdf", name: "2026_tax", extension: "pdf")))
        XCTAssertFalse(manager.shouldExclude(FileItem(path: "/p/notes.pdf", name: "notes", extension: "pdf")))
        XCTAssertFalse(manager.shouldExclude(FileItem(path: "/p/tax.txt", name: "tax", extension: "txt")))

        // Negated rule excludes files that do NOT match.
        let negatedMatcher = ExclusionMatcher(rules: [ExclusionRule(type: .fileExtension, pattern: "pdf", negated: true)])
        XCTAssertFalse(negatedMatcher.shouldExclude(FileItem(path: "/p/a.pdf", name: "a", extension: "pdf")))
        XCTAssertTrue(negatedMatcher.shouldExclude(FileItem(path: "/p/a.txt", name: "a", extension: "txt")))

        // Auto-generated label when description is blank.
        manager.addRule(
            ExclusionRule(
                type: .fileSize,
                description: "   ",
                numericValue: 2_048,
                comparisonGreater: true,
                sizeUnit: .gigabytes
            )
        )
        XCTAssertEqual(try XCTUnwrap(manager.rules.last).description, "Files larger than 2 GB")

        // Blank text patterns never match everything.
        for rule in manager.rules { manager.removeRule(rule) }
        [
            ExclusionRule(type: .fileExtension, pattern: ""),
            ExclusionRule(type: .fileName, pattern: "   "),
            ExclusionRule(type: .folderName, pattern: "\n"),
            ExclusionRule(type: .pathContains, pattern: "\t"),
            ExclusionRule(type: .regex, pattern: "")
        ].forEach(manager.addRule)
        let report = FileItem(path: "/Users/test/Documents/report.pdf", name: "report", extension: "pdf")
        XCTAssertFalse(manager.shouldExclude(report))
        XCTAssertNil(manager.firstMatchingRule(for: report))
    }

    @MainActor
    func testCompoundGroupFinderTagAndBlockingRule() {
        let groupID = UUID()
        let oldDate = Date(timeIntervalSinceNow: -60 * 60 * 24 * 60)
        manager.addRule(ExclusionRule(type: .fileType, conditionGroupID: groupID, fileTypeCategory: .videos))
        manager.addRule(ExclusionRule(type: .fileSize, conditionGroupID: groupID, numericValue: 1_024, comparisonGreater: true, sizeUnit: .gigabytes))
        manager.addRule(ExclusionRule(type: .modificationDate, conditionGroupID: groupID, numericValue: 30, comparisonGreater: true, ageUnit: .days, ageIntervalSeconds: 60 * 60 * 24 * 30))

        XCTAssertTrue(manager.shouldExclude(FileItem(path: "/p/archive.mp4", name: "archive", extension: "mp4", size: 2_147_483_648, modificationDate: oldDate)))
        XCTAssertFalse(manager.shouldExclude(FileItem(path: "/p/small.mp4", name: "small", extension: "mp4", size: 100, modificationDate: oldDate)))
        XCTAssertFalse(manager.shouldExclude(FileItem(path: "/p/archive.pdf", name: "archive", extension: "pdf", size: 2_147_483_648, modificationDate: oldDate)))

        // Finder tag file matching + directory pruning.
        let tagMatcher = ExclusionMatcher(rules: [ExclusionRule(type: .finderTag, pattern: String(FinderTagColor.red.rawValue))])
        XCTAssertTrue(tagMatcher.shouldExclude(FileItem(path: "/p/keep.txt", name: "keep", extension: "txt", finderLabelNumber: FinderTagColor.red.rawValue)))
        XCTAssertFalse(tagMatcher.shouldExclude(FileItem(path: "/p/move.txt", name: "move", extension: "txt", finderLabelNumber: FinderTagColor.blue.rawValue)))
        let privateDir = URL(fileURLWithPath: "/project/Private")
        XCTAssertTrue(tagMatcher.shouldPruneDirectory(at: privateDir, finderLabelNumber: FinderTagColor.red.rawValue))
        XCTAssertFalse(tagMatcher.shouldPruneDirectory(at: privateDir, finderLabelNumber: FinderTagColor.blue.rawValue))

        // Blocking rule identifies exact directory rule.
        let matchingRule = ExclusionRule(type: .pathContains, pattern: "/Users/test/Downloads")
        manager.addRule(ExclusionRule(type: .folderName, pattern: "Cache"))
        manager.addRule(matchingRule)
        XCTAssertEqual(manager.blockingRule(forDirectoryAt: URL(fileURLWithPath: "/Users/test/Downloads"))?.id, matchingRule.id)
    }

    func testCompiledMatcherDateRefreshMinutesPruningAndConcurrency() async {
        let ref = Date(timeIntervalSince1970: 2_000_000_000)

        let daysMatcher = ExclusionMatcher(
            rules: [ExclusionRule(type: .modificationDate, numericValue: 30, comparisonGreater: true)],
            referenceDate: ref
        )
        XCTAssertTrue(daysMatcher.shouldExclude(FileItem(path: "/p/a.txt", name: "a", extension: "txt", creationDate: ref, modificationDate: ref.addingTimeInterval(-60 * 86_400))))
        XCTAssertFalse(daysMatcher.needsRefresh(at: ref.addingTimeInterval(59)))
        XCTAssertTrue(daysMatcher.needsRefresh(at: ref.addingTimeInterval(60)))
        let refreshedAt = ref.addingTimeInterval(120)
        XCTAssertFalse(daysMatcher.refreshed(at: refreshedAt).needsRefresh(at: refreshedAt))

        let minutesMatcher = ExclusionMatcher(
            rules: [ExclusionRule(type: .modificationDate, numericValue: 30.0 / 1_440.0, comparisonGreater: true, ageUnit: .minutes, ageIntervalSeconds: 1_800)],
            referenceDate: ref
        )
        XCTAssertTrue(minutesMatcher.shouldExclude(FileItem(path: "/p/old.txt", name: "old", extension: "txt", modificationDate: ref.addingTimeInterval(-1_801))))

        // Only safe positive directory rules prune traversal.
        let positive = ExclusionMatcher(rules: [ExclusionRule(type: .folderName, pattern: "node_modules")])
        let negated = ExclusionMatcher(rules: [ExclusionRule(type: .folderName, pattern: "node_modules", negated: true)])
        let nodeDir = URL(fileURLWithPath: "/project/node_modules/package")
        XCTAssertTrue(positive.shouldPruneDirectory(at: nodeDir))
        XCTAssertFalse(negated.shouldPruneDirectory(at: nodeDir))

        // Concurrent 100k evaluation safety.
        let concurrentMatcher = ExclusionMatcher(rules: [
            ExclusionRule(type: .regex, pattern: "^skip_"),
            ExclusionRule(type: .fileExtension, pattern: "tmp")
        ])
        let total = await withTaskGroup(of: Int.self, returning: Int.self) { group in
            for worker in 0..<4 {
                group.addTask {
                    var count = 0
                    for index in stride(from: worker, to: 100_000, by: 4) {
                        let name = index.isMultiple(of: 2) ? "skip_\(index)" : "keep_\(index)"
                        if concurrentMatcher.shouldExclude(path: "/large/\(name).txt", name: name, pathExtension: "txt") {
                            count += 1
                        }
                    }
                    return count
                }
            }
            var sum = 0
            for await partial in group { sum += partial }
            return sum
        }
        XCTAssertEqual(total, 50_000)
    }

    @MainActor
    func testExclusionEnforcerRemovesNestedViolationsAndEmptiedFoldersAndMappings() {
        let excludedFile = FileItem(path: "/p/Temp/secret.tmp", name: "secret", extension: "tmp")
        let allowedFile = FileItem(path: "/p/Documents/report.pdf", name: "report", extension: "pdf")
        manager.addRule(ExclusionRule(type: .pathContains, pattern: "/Temp/", pathMatchMode: .substring))

        let plan = OrganizationPlan(suggestions: [
            FolderSuggestion(
                folderName: "Documents",
                files: [allowedFile],
                subfolders: [
                    FolderSuggestion(
                        folderName: "Temp",
                        files: [excludedFile],
                        fileRenameMappings: [FileRenameMapping(originalFile: excludedFile, suggestedName: "renamed.txt")],
                        fileTagMappings: [FileTagMapping(originalFile: excludedFile, tags: ["stale"])]
                    )
                ],
                fileRenameMappings: [FileRenameMapping(originalFile: excludedFile, suggestedName: "stale.txt")],
                fileTagMappings: [FileTagMapping(originalFile: excludedFile, tags: ["stale"])]
            )
        ])

        let result = ExclusionEnforcer(exclusionManager: manager).validate(plan)
        let cleaned = result.cleanedPlan?.suggestions.first
        XCTAssertFalse(result.isValid)
        XCTAssertEqual(result.violationCount, 1)
        XCTAssertEqual(result.violations.first?.file.id, excludedFile.id)
        XCTAssertEqual(cleaned?.files, [allowedFile])
        XCTAssertTrue(cleaned?.subfolders.isEmpty == true)
        XCTAssertTrue(cleaned?.fileRenameMappings.isEmpty == true)
        XCTAssertTrue(cleaned?.fileTagMappings.isEmpty == true)
        XCTAssertEqual(result.cleanedPlan?.unorganizedFiles, [excludedFile])
    }

    @MainActor
    func testNaturalLanguageMigrationDisabledPromptOmissionLegacyRemovalAndClearPersistence() async throws {
        let suiteName = "ExclusionRulesTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Legacy natural-language path migrates to structured rule.
        defaults.set(["Leave /Users/test/Archive alone"], forKey: "naturalLanguageExceptions")
        let migrated = ExclusionRulesManager(userDefaults: defaults)
        await migrated.loadPersistedState()
        XCTAssertTrue(migrated.naturalLanguageExceptions.isEmpty)
        let migratedRule = try XCTUnwrap(migrated.rules.first { $0.pattern == "/Users/test/Archive" })
        XCTAssertEqual(migratedRule.type, .pathContains)
        XCTAssertEqual(migratedRule.isAIGenerated, true)

        // Folder-name NL exception can migrate to structured rule.
        let folderRule = try XCTUnwrap(
            NaturalLanguageException(text: "Exclude any folder named Archive and everything inside it.").confidentlyStructuredRule
        )
        XCTAssertEqual(folderRule.type, .folderName)
        XCTAssertEqual(folderRule.pattern, "Archive")
        XCTAssertEqual(folderRule.isAIGenerated, true)

        // Disabled NL exception omitted from prompts while retaining referencedPaths.
        migrated.addNaturalLanguageException("Leave ~/Documents/Archive alone")
        var exception = try XCTUnwrap(migrated.naturalLanguageExceptions.first)
        exception.isEnabled = false
        migrated.updateNaturalLanguageException(exception)
        XCTAssertTrue(migrated.sanitizedExceptionsForPrompt.isEmpty)
        XCTAssertEqual(exception.referencedPaths, ["~/Documents/Archive"])

        // Legacy learnings-linked rule removal preserves manual rules and supports pattern scoping.
        let legacyCache = ExclusionRule(type: .folderName, pattern: "Cache", description: ExclusionRulesManager.legacyLearningsLinkedDescription)
        let legacyTemp = ExclusionRule(type: .folderName, pattern: "Temp", description: ExclusionRulesManager.legacyLearningsLinkedDescription)
        let manualCache = ExclusionRule(type: .folderName, pattern: "Cache", description: "Manual cache exclusion")
        manager.addRule(legacyCache)
        manager.addRule(legacyTemp)
        manager.addRule(manualCache)

        manager.removeLegacyLearningsLinkedRules(matchingLearningPattern: "/Users/test/Downloads/Cache")
        XCTAssertFalse(manager.rules.contains { $0.id == legacyCache.id })
        XCTAssertTrue(manager.rules.contains { $0.id == legacyTemp.id })
        XCTAssertTrue(manager.rules.contains { $0.id == manualCache.id })

        manager.removeLegacyLearningsLinkedRules()
        XCTAssertFalse(manager.rules.contains { $0.id == legacyTemp.id })
        XCTAssertTrue(manager.rules.contains { $0.id == manualCache.id })

        // Cleared rules stay empty across relaunch instead of re-seeding built-in defaults.
        let freshSuite = "ExclusionRulesTests.fresh.\(UUID().uuidString)"
        let freshDefaults = try XCTUnwrap(UserDefaults(suiteName: freshSuite))
        defer { freshDefaults.removePersistentDomain(forName: freshSuite) }

        let freshInstall = ExclusionRulesManager(userDefaults: freshDefaults)
        await freshInstall.loadPersistedState()
        XCTAssertTrue(freshInstall.rules.contains { $0.pattern == "node_modules" })
        freshInstall.clearAllRules()
        XCTAssertTrue(freshInstall.rules.isEmpty)

        let relaunched = ExclusionRulesManager(userDefaults: freshDefaults)
        await relaunched.loadPersistedState()
        XCTAssertTrue(relaunched.rules.isEmpty)
    }

    func testNaturalLanguageExclusionResolverDecoding() throws {
        let ordinary = try NaturalLanguageExclusionResolver.decodeRules(from: """
        [
          {"kind":"folder_name","pattern":"Archive","description":"Archive folders"},
          {"kind":"file_size","value":2,"unit":"GB","comparison":"larger","description":"Large files"},
          {"kind":"modification_age","value":30,"unit":"minutes","comparison":"newer"}
        ]
        """)
        XCTAssertEqual(ordinary.map(\.type), [.folderName, .fileSize, .modificationDate])
        XCTAssertEqual(ordinary[0].pattern, "Archive")
        XCTAssertEqual(ordinary[1].numericValue, 2_048)
        XCTAssertEqual(ordinary[1].sizeUnit, .gigabytes)
        XCTAssertEqual(ordinary[2].ageUnit, .minutes)
        XCTAssertEqual(ordinary[2].ageIntervalSeconds, 1_800)
        XCTAssertEqual(ordinary[2].comparisonGreater, false)
        XCTAssertTrue(ordinary.allSatisfy { $0.isAIGenerated == true })

        let withSupplement = try NaturalLanguageExclusionResolver.decodeResolution(from: """
        {
          "tools": [
            {"kind":"finder_tag","finderTag":"purple","description":"Protected"},
            {"kind":"file_name_contains","pattern":"Draft","caseSensitive":true,"negated":false}
          ],
          "supplementalDescription": "Keep sibling project files together."
        }
        """)
        XCTAssertEqual(withSupplement.rules.map(\.type), [.finderTag, .fileName])
        XCTAssertEqual(withSupplement.rules[0].pattern, String(FinderTagColor.purple.rawValue))
        XCTAssertTrue(withSupplement.rules[1].caseSensitive)
        XCTAssertFalse(withSupplement.rules[1].negated)
        XCTAssertEqual(withSupplement.supplementalDescription, "Keep sibling project files together.")

        let grouped = try NaturalLanguageExclusionResolver.decodeResolution(from: """
        {
          "rules": [
            {"kind":"file_category","category":"Videos","group":"old-large-videos"},
            {"kind":"file_size","value":1,"unit":"GB","comparison":"larger","group":"old-large-videos"},
            {"kind":"modification_age","value":30,"unit":"days","comparison":"older","group":"old-large-videos"}
          ]
        }
        """)
        XCTAssertEqual(grouped.rules.count, 3)
        XCTAssertEqual(Set(grouped.rules.compactMap(\.conditionGroupID)).count, 1)
        XCTAssertTrue(grouped.rules.allSatisfy { $0.conditionGroupID != nil })

        let variations = try NaturalLanguageExclusionResolver.decodeResolution(from: """
        {
          "rules": [
            {"type":"file_type","category":"Video","conditionGroup":"large-videos"},
            {"tool":"file-size","value":"1","unit":"gigabytes","comparison":"greater_than","conditionGroup":"large-videos"}
          ]
        }
        """)
        XCTAssertEqual(variations.rules.map(\.type), [.fileType, .fileSize])
        XCTAssertEqual(variations.rules[1].numericValue, 1_024)
        XCTAssertEqual(Set(variations.rules.compactMap(\.conditionGroupID)).count, 1)
    }
}
