import Foundation
import HyperOverlayRuntime
import Testing

@Test func plainTextCleanupKeepsBothLinkedTerms() {
    let source = "[semi-automatic](https://one.test) [designated marksman rifle](https://two.test)/[sniper rifle](https://three.test)"
    #expect(PlainTextCleanup.plainText(source) == "semi-automatic designated marksman rifle/sniper rifle")
    #expect(PlainTextCleanup.keepingFirstLinkedAlternative(source) == "semi-automatic designated marksman rifle")
}

@Test func plainTextCleanupStripsNestedEmphasisAndUnwrapsLinks() {
    let source = #"  ***A __bold__ term***, [the _other_ [label]](https://example.test/a_(b) "title") and [[Target|**another** term]]. [[Page Name]]!"#
    #expect(PlainTextCleanup.plainText(source) == "  A bold term, the other [label] and another term. Page Name!")
}

@Test func plainTextCleanupPreservesSpacingAndUnrelatedSyntax() {
    let source = "  path/to/file  and/or  https://example.test/a*b*c\r\n\t`a * b [x](a)`\n\n- **next**\n"
    let expected = "  path/to/file  and/or  https://example.test/a*b*c\r\n\t`a * b [x](a)`\n\n- next\n"
    #expect(PlainTextCleanup.plainText(source) == expected)
    #expect(PlainTextCleanup.keepingFirstLinkedAlternative(source) == nil)
}

@Test func plainTextCleanupPreservesUnmatchedAndEscapedSyntax() {
    let source = #"foo_bar_baz [broken](no close `[x](a)` \*literal\* \[[wiki]] ![*image*](image.png)."#
    #expect(PlainTextCleanup.plainText(source) == source)
    let accepted = #"[x\] y `\*z`](https://example.test/a\(b\)) [title](<a b> "c")"#
    #expect(PlainTextCleanup.plainText(accepted) == #"x] y `\*z` title"#)
}

@Test func plainTextCleanupPreservesFencedCode() {
    let source = "~~~swift\nlet string = \"**[code](url)**\"\n~~~~\n**prose**"
    #expect(PlainTextCleanup.plainText(source) == "~~~swift\nlet string = \"**[code](url)**\"\n~~~~\nprose")
}

@Test func plainTextCleanupKeepsFirstInEachAdjacentLinkChain() {
    let source = "[[A|alpha]] / [bravo](b)\t/ [[C]] + [delta](d) / [echo](e); six/seven"
    #expect(PlainTextCleanup.plainText(source) == "alpha / bravo\t/ C + delta / echo; six/seven")
    #expect(PlainTextCleanup.keepingFirstLinkedAlternative(source) == "alpha + delta; six/seven")
    #expect(PlainTextCleanup.keepingFirstLinkedAlternative("**[a](u)** / _[b](v)_") == "a")
    for literal in ["[a](u) // [b](v)", "[a](u)/plain", "plain/[b](v)", "[a](u) /\n[b](v)"] {
        #expect(PlainTextCleanup.keepingFirstLinkedAlternative(literal) == nil)
    }
}

@Test func plainTextCleanupUsesRichLinkRangesWithoutGuessingFromSlashes() {
    let source = "👩🏽‍💻 linked / other and/or plain"
    let text = source as NSString
    let links = [text.range(of: "linked"), text.range(of: "other")]
    #expect(PlainTextCleanup.keepingFirstLinkedAlternative(source, richLinkRanges: links) == "👩🏽‍💻 linked and/or plain")
    #expect(PlainTextCleanup.keepingFirstLinkedAlternative(source) == nil)
    #expect(PlainTextCleanup.keepingFirstLinkedAlternative(
        source, richLinkRanges: [NSRange(location: -1, length: 1), links[1]]
    ) == nil)
    #expect(PlainTextCleanup.keepingFirstLinkedAlternative(
        "**bold**/**other**", richLinkRanges: [NSRange(location: 0, length: 8), NSRange(location: 9, length: 9)]
    ) == "bold")
}
