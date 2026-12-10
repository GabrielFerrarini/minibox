import Foundation
import PrismTool
import Testing

@Suite("Prism YouTube Transcript, Subtitles & Smart Long-Text Chunking")
struct PrismLongInputTests {
    @Test("YouTube video ID extraction handles watch, short, live, shorts, embed, and rejects non-YouTube URLs")
    func youtubeVideoIDExtraction() {
        #expect(PrismYouTubeTranscriptFetcher.extractVideoID(from: "https://www.youtube.com/watch?v=dQw4w9WgXcQ") == "dQw4w9WgXcQ")
        #expect(PrismYouTubeTranscriptFetcher.extractVideoID(from: "https://youtu.be/dQw4w9WgXcQ?t=120") == "dQw4w9WgXcQ")
        #expect(PrismYouTubeTranscriptFetcher.extractVideoID(from: "https://youtube.com/live/abcDEF123_-?feature=share") == "abcDEF123_-")
        #expect(PrismYouTubeTranscriptFetcher.extractVideoID(from: "https://m.youtube.com/shorts/1234567890a") == "1234567890a")
        #expect(PrismYouTubeTranscriptFetcher.extractVideoID(from: "https://example.com/watch?v=dQw4w9WgXcQ") == nil)
        #expect(PrismYouTubeTranscriptFetcher.extractVideoID(from: "A multi-line paragraph\nwith https://youtu.be/dQw4w9WgXcQ inside") == nil)
    }

    @Test("YouTube JSON3 and XML caption parsers produce clean timestamped paragraphs")
    func youtubeCaptionParsers() {
        let json3 = """
        {
          "events": [
            {"tStartMs": 0, "segs": [{"utf8": "Welcome to the podcast."}]},
            {"tStartMs": 5000, "segs": [{"utf8": "Today we talk about Postgres."}]},
            {"tStartMs": 65000, "segs": [{"utf8": "Minute one deep dive."}]}
          ]
        }
        """
        let parsedJSON = PrismYouTubeTranscriptFetcher.parseJSON3Transcript(data: Data(json3.utf8))
        #expect(parsedJSON?.contains("[00:00]") == true)
        #expect(parsedJSON?.contains("Today we talk about Postgres.") == true)
        #expect(parsedJSON?.contains("[01:05]") == true)

        let xml = """
        <transcript>
          <text start="0.0" dur="3.2">Hello &amp; welcome</text>
          <text start="62.5" dur="4.0">It&amp;#39;s minute one</text>
        </transcript>
        """
        let parsedXML = PrismYouTubeTranscriptFetcher.parseTimedTextXML(xml)
        #expect(parsedXML.contains("[00:00] Hello & welcome"))
        #expect(parsedXML.contains("[01:02] It's minute one"))
        #expect(PrismYouTubeTranscriptFetcher.extractInnertubeAPIKey(from: #"{"INNERTUBE_API_KEY":"AIzaTestKey123"}"#) == "AIzaTestKey123")
    }

    @Test("PrismSubtitleParser cleans SRT & rolling VTT captions and deduplicates repeated lines")
    func subtitleParserCleansVTTAndSRT() {
        let vtt = """
        WEBVTT
        Kind: captions
        Language: en

        00:00:01.000 --> 00:00:03.000
        <c>Welcome everyone</c>

        00:00:03.000 --> 00:00:05.000
        Welcome everyone
        to this episode

        00:01:04.500 --> 00:01:08.000
        Now let's discuss scaling.
        """
        let clean = PrismSubtitleParser.parse(vtt)
        #expect(clean.contains("[00:01] Welcome everyone to this episode"))
        #expect(clean.contains("[01:04] Now let's discuss scaling."))
        #expect(!clean.contains("WEBVTT"))
        #expect(!clean.contains("<c>"))
    }

    @Test("PrismLongTextChunker splits giant documents losslessly and retrieves middle excerpts for follow-up questions")
    func longTextChunkingAndMiddleRetrieval() {
        let intro = "# 3-Hour Systems Engineering Podcast\nHost: Alice & Bob\n\n"
        let fillerA = String(repeating: "General architecture discussion about caching and queues. ", count: 140)
        let middleNeedle = "\n\n[01:14:20] Specifically regarding Postgres vacuum tuning: we lowered autovacuum_naptime to 15 seconds and saw p99 latency drop by 62%.\n\n"
        let fillerB = String(repeating: "Closing remarks on hiring, culture, and team velocity. ", count: 140)
        let hugeDoc = intro + fillerA + middleNeedle + fillerB

        // 1. Chunker preserves full coverage including the middle
        let chunks = PrismLongTextChunker.splitIntoChunks(hugeDoc, targetChunkChars: 4_000)
        #expect(chunks.count >= 3)
        let rejoined = chunks.map(\.text).joined(separator: "\n\n")
        #expect(rejoined.contains("autovacuum_naptime"))

        // 2. Follow-up retriever finds the exact middle section even under tight character budget
        let retrieved = PrismLongTextChunker.relevantContext(
            from: hugeDoc,
            query: "what did they say about Postgres autovacuum tuning?",
            maxCharacters: 5_000
        )
        #expect(retrieved.wasFiltered == true)
        #expect(retrieved.text.contains("3-Hour Systems Engineering Podcast"))
        #expect(retrieved.text.contains("autovacuum_naptime"))
        #expect(retrieved.text.contains("62%"))
    }

    @Test("PrismTickerDistiller parses structured JSON, normalizes priority/channel, and falls back cleanly")
    func tickerDistillerParsingAndFallback() {
        let raw = """
        <think>summarizing</think>
        {
          "headline": "Deploy blocked on Redis migration timeout",
          "details": "- Timeout hit after 90s on staging\\n- Rollback ready",
          "priority": "urgent",
          "channel": "Deploy Alerts"
        }
        """
        let parsed = PrismTickerDistiller.parse(raw: raw, fallbackSource: "source")
        #expect(parsed?.headline == "Deploy blocked on Redis migration timeout")
        #expect(parsed?.priority == "urgent")
        #expect(parsed?.channel == "deploy-alerts")
        #expect(parsed?.details.contains("Rollback ready") == true)

        let fb = PrismTickerDistiller.fallback(from: "Line one headline\nMore details below")
        #expect(fb.headline == "Line one headline")
        #expect(fb.channel == "prism-radar")
        #expect(fb.priority == "normal")
    }
}
