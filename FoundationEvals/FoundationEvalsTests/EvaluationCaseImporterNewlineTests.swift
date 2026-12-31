import Foundation
import Testing
@testable import FoundationEvals

struct EvaluationCaseImporterNewlineTests {
    private let mapping = EvaluationCaseImportMapping(nameColumn: "name", promptColumn: "prompt", expectedColumn: "expected")

    /// Distinguish escaped quotes from malformed trailing text and report the physical source line.
    @Test(arguments: ["\n", "\r\n", "\r"])
    func csvRejectsTextAfterClosingQuote(newline: String) throws {
        let source = ["name,prompt,expected", "First,Ask,\"cat", "dog\"extra"].joined(separator: newline)
        do {
            _ = try EvaluationCaseImporter.preview(data: Data(source.utf8), format: .csv, mapping: mapping)
            Issue.record("The reference must not absorb trailing characters")
        } catch EvaluationCaseImportError.invalidQuote(let line) {
            #expect(line == 3)
        }
        let escaped = Data(("name,prompt,expected" + newline + "First,Ask,\"cat\"\"dog\"").utf8)
        let preview = try EvaluationCaseImporter.preview(data: escaped, format: .csv, mapping: mapping)
        #expect(preview.rows.first?.expected == "cat\"dog")
    }

    /// Count only structurally valid rows even when the offending field is unmapped.
    @Test func jsonLinesInvalidUnmappedColumnDoesNotConsumePreviewLimit() throws {
        let data = Data("""
            {"name":"First","prompt":"Ask","expected":"Answer","count":1,"flag":true}
            {"name":"Second","prompt":"Ask","expected":"Answer","count":null}
            """.utf8)
        let preview = try EvaluationCaseImporter.preview(data: data, format: .jsonLines, mapping: mapping, limit: 1)
        #expect(!preview.canImport)
        #expect(preview.totalValidRowCount == 1)
        #expect(preview.rows.map(\.sourceLine) == [2])
        #expect(preview.issues.map(\.line) == [1, 1])
    }

    @Test(arguments: ["\n", "\r\n", "\r"])
    func csvSeparatesRecordsAndPreservesQuotedNewlines(newline: String) throws {
        let source = ["name,prompt,expected", "First,\"Ask" + newline + "about apple\",apple", "Second,Banana,banana", ""].joined(separator: newline)
        let data = Data(source.utf8)
        #expect(try EvaluationCaseImporter.columns(in: data, format: .csv) == ["name", "prompt", "expected"])
        let preview = try EvaluationCaseImporter.preview(data: data, format: .csv, mapping: mapping)
        #expect(preview.canImport)
        #expect(preview.totalValidRowCount == 2)
        #expect(preview.rows.map(\.sourceLine) == [2, 4])
        #expect(preview.rows.map(\.prompt) == ["Ask" + newline + "about apple", "Banana"])
        #expect(preview.rows.map(\.expected) == ["apple", "banana"])
        let cases = try EvaluationCaseImporter.cases(data: data, format: .csv, mapping: mapping, maximumCases: 10)
        #expect(cases.map(\.prompt) == preview.rows.map(\.prompt))
    }

    @Test(arguments: ["\n", "\r\n", "\r"])
    func jsonLinesSeparatesRecordsAndCountsBlankLines(newline: String) throws {
        let source = [#"{"name":"First","prompt":"Apple","expected":"apple"}"#, "", #"{"name":"Second","prompt":"Banana","expected":"banana"}"#, ""].joined(separator: newline)
        let data = Data(source.utf8)
        #expect(try EvaluationCaseImporter.columns(in: data, format: .jsonLines) == ["expected", "name", "prompt"])
        let preview = try EvaluationCaseImporter.preview(data: data, format: .jsonLines, mapping: mapping)
        #expect(preview.canImport)
        #expect(preview.rows.map(\.sourceLine) == [1, 3])
        #expect(preview.rows.map(\.prompt) == ["Apple", "Banana"])
        let cases = try EvaluationCaseImporter.cases(data: data, format: .jsonLines, mapping: mapping, maximumCases: 10)
        #expect(cases.count == 2)
    }

    @Test(arguments: ["\n", "\r\n", "\r"])
    func csvPreservesQuotedCarriageReturnsAtExpectedValueBoundaries(newline: String) throws {
        // Exercise both a record separator and EOF after the final quoted field.
        let source = ["name,prompt,expected", "First,Ask,\"\ranswer\r\"", "Second,Ask,\"\r\""].joined(separator: newline)
        let data = Data(source.utf8)
        let preview = try EvaluationCaseImporter.preview(data: data, format: .csv, mapping: mapping)
        #expect(preview.canImport)
        #expect(preview.rows.map(\.expected) == ["\ranswer\r", "\r"])
        let cases = try EvaluationCaseImporter.cases(data: data, format: .csv, mapping: mapping, maximumCases: 10)
        #expect(cases.map(\.expected) == ["\ranswer\r", "\r"])
    }

    @Test func windowsCSVReportsTheActualInvalidRow() throws {
        let data = Data("name,prompt,expected\r\nFirst,Apple,apple\r\nSecond,,banana\r\n".utf8)
        let preview = try EvaluationCaseImporter.preview(data: data, format: .csv, mapping: mapping)
        #expect(!preview.canImport)
        #expect(preview.issues.map(\.line) == [3])
        #expect(throws: EvaluationCaseImportError.self) {
            try EvaluationCaseImporter.cases(data: data, format: .csv, mapping: mapping, maximumCases: 10)
        }
    }
}
