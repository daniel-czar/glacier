import Foundation
import Testing
@testable import OmniCore
@testable import OmniModels

@Test func paperSearchRequestIsTheRoutineFastRoute() throws {
    let request = PaperSearchGenerator.request(description: "banking to 45 degrees")
    #expect(request.commandID == "paper.search")
    #expect(request.prompt.contains("Description: banking to 45 degrees"))
    let route = try #require(ModelProviderPolicy.v6.command(named: "paper.search"))
    #expect(route.primaryProfileIDs == [ProviderRuntimeCatalog.cerebrasFastProfileID])
    #expect(ProviderRuntimeCatalog.routineCommandIDs.contains("paper.search"))
}

@Test func paperSearchParsesOnlyASearchInTheToolsGrammar() throws {
    #expect(try PaperSearchGenerator.parse(#"{"search": "Cleveland McGill 1988 shape"}"#) == "Cleveland McGill 1988 shape")
    #expect(try PaperSearchGenerator.parse("{}") == nil)
    // The prompt's longest shape (three names, a year, three words) is accepted.
    #expect(try PaperSearchGenerator.parse(#"{"search": "vaswani shazeer parmar 2017 attention all need"}"#)
        == "vaswani shazeer parmar 2017 attention all need")
    #expect(try PaperSearchGenerator.parse(#"{"search": null}"#) == nil)
    #expect(try PaperSearchGenerator.parse(#"{"search": ""}"#) == nil)
    // A citation, an identifier, a search without a year, or extra keys are refused.
    #expect(throws: PaperSearchError.invalidReply) {
        try PaperSearchGenerator.parse(#"{"search": "William S. Cleveland, Marylyn E. McGill & Robert McGill (1988) The Shape Parameter of a Two-Variable Graph"}"#)
    }
    #expect(throws: PaperSearchError.invalidReply) { try PaperSearchGenerator.parse(#"{"search": "10.1080/01621459.1988.10478598"}"#) }
    #expect(throws: PaperSearchError.invalidReply) { try PaperSearchGenerator.parse(#"{"search": "cleveland mcgill"}"#) }
    #expect(throws: PaperSearchError.invalidReply) { try PaperSearchGenerator.parse(#"{"search": "cleveland 1988", "citation": "x"}"#) }
    #expect(throws: PaperSearchError.invalidReply) { try PaperSearchGenerator.parse("cleveland 1988") }
}
