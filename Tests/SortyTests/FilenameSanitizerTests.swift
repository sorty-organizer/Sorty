import XCTest
@testable import SortyLib
@testable import SortyCore
@testable import SortyFileSystem

final class FilenameSanitizerTests: XCTestCase {
    func testSanitizeValidCasesAndDiagnostics() throws {
        let invalid = FilenameSanitizer.sanitize("inv:alid/na\\me.txt", preservingExtension: "txt")
        XCTAssertEqual(invalid.sanitizedName, "inv-alid-na-me.txt")
        XCTAssertTrue(invalid.hadInvalidCharacters)

        let trimmed = FilenameSanitizer.sanitize("  report.final.  ", preservingExtension: "pdf")
        XCTAssertEqual(trimmed.sanitizedName, "report.pdf")
        XCTAssertTrue(trimmed.hadTrimming)
        XCTAssertTrue(trimmed.extensionAdjusted)

        let ext = FilenameSanitizer.sanitize("photo.png", preservingExtension: "jpg", enforceExtension: true)
        XCTAssertEqual(ext.sanitizedName, "photo.jpg")
        XCTAssertTrue(ext.extensionAdjusted)

        let unicode = FilenameSanitizer.sanitize("Q4_レポート_😀.pdf", preservingExtension: "pdf")
        XCTAssertEqual(unicode.sanitizedName, "Q4_レポート_😀.pdf")
        XCTAssertFalse(unicode.exceededMaxBytes)

        let maxBytes = FilenameSanitizer.sanitize(String(repeating: "a", count: 400) + ".txt", preservingExtension: "txt")
        let truncated = try XCTUnwrap(maxBytes.sanitizedName)
        XCTAssertLessThanOrEqual(FilenameSanitizer.utf8ByteCount(truncated), FilenameSanitizer.maxFilenameBytes)
        XCTAssertTrue(truncated.hasSuffix(".txt"))
        XCTAssertTrue(maxBytes.exceededMaxBytes)

        let recommended = FilenameSanitizer.sanitize(String(repeating: "b", count: 80) + ".txt", preservingExtension: "txt")
        XCTAssertTrue(recommended.isValid)
        XCTAssertTrue(recommended.exceededRecommendedLength)
        XCTAssertFalse(recommended.warnings.isEmpty)
    }

    func testSanitizeRejectsInvalidNames() {
        for name in [".", ".."] {
            let result = FilenameSanitizer.sanitize(name)
            XCTAssertFalse(result.isValid)
            XCTAssertNil(result.sanitizedName)
            XCTAssertTrue(result.isReservedName)
        }

        let extOnly = FilenameSanitizer.sanitize(".pdf", preservingExtension: "pdf")
        XCTAssertFalse(extOnly.isValid)
        XCTAssertTrue(extOnly.isExtensionOnly)

        let empty = FilenameSanitizer.sanitize("   ")
        XCTAssertFalse(empty.isValid)
        XCTAssertTrue(empty.isEmpty)
    }

    func testFilenameNormalizerOptionsAndProtectedNames() {
        let cases: [(input: String, original: String, options: RenameNamingOptions, expected: String?)] = [
            ("2026-03-19 Signed Service Agreement.pdf", "scan_001.pdf", .init(separator: .spaces, caseStyle: .natural), "2026-03-19 Signed Service Agreement.pdf"),
            ("Signed Service Agreement.pdf", "scan.pdf", .init(separator: .underscore, caseStyle: .snake), "signed_service_agreement.pdf"),
            ("Signed Service Agreement.pdf", "scan.pdf", .init(separator: .hyphen, caseStyle: .kebab), "signed-service-agreement.pdf"),
            ("signed service agreement.pdf", "scan.pdf", .init(caseStyle: .pascal), "SignedServiceAgreement.pdf"),
            ("signed service agreement.pdf", "scan.pdf", .init(caseStyle: .camel), "signedServiceAgreement.pdf"),
            ("Very Long Signed Service Agreement For Acme Corporation.pdf", "scan.pdf", .init(maxFilenameLength: 24), "Very Long Signed Ser.pdf"),
            ("Invoice: Acme/April\\2026.pdf", "scan.pdf", .default, "Invoice Acme April 2026.pdf"),
            ("Environment Settings.env", ".env", .default, nil),
            ("Version 1.2.3.txt", "v1.2.3.txt", .default, nil),
        ]
        for c in cases {
            XCTAssertEqual(
                FilenameNormalizer.normalize(c.input, originalFilename: c.original, options: c.options),
                c.expected,
                c.input
            )
        }
    }

    func testFilenameNormalizerUniquesDuplicateNames() {
        var names: Set<String> = ["Invoice.pdf"]
        XCTAssertEqual(FilenameNormalizer.uniqued("Invoice.pdf", against: &names), "Invoice_1.pdf")
        XCTAssertTrue(names.contains("Invoice_1.pdf"))
    }
}
