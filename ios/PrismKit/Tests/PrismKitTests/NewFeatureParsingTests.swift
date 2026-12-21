import XCTest
@testable import PrismKit

final class NewFeatureParsingTests: XCTestCase {
    // MARK: - Radio / next panel

    func testParseRadioPanelWithDirectAndWrappedItems() throws {
        let json = """
        {
          "contents": {
            "singleColumnMusicWatchNextResultsRenderer": {
              "tabbedRenderer": {
                "watchNextTabbedResultsRenderer": {
                  "tabs": [{
                    "tabRenderer": {
                      "content": {
                        "musicQueueRenderer": {
                          "content": {
                            "playlistPanelRenderer": {
                              "contents": [
                                {
                                  "playlistPanelVideoRenderer": {
                                    "videoId": "seed1",
                                    "title": {"runs": [{"text": "First Song"}]},
                                    "longBylineText": {"runs": [{"text": "Artist One"}, {"text": " • "}, {"text": "Album"}, {"text": " • "}, {"text": "2020"}]},
                                    "lengthText": {"runs": [{"text": "3:45"}]},
                                    "thumbnail": {"thumbnails": [{"url": "https://example.com/a.jpg", "width": 60, "height": 60}]}
                                  }
                                },
                                {
                                  "playlistPanelVideoWrapperRenderer": {
                                    "primaryRenderer": {
                                      "playlistPanelVideoRenderer": {
                                        "videoId": "next2",
                                        "title": {"runs": [{"text": "Second Song"}]},
                                        "longBylineText": {"runs": [{"text": "Artist Two"}, {"text": " • "}, {"text": "Single"}]},
                                        "lengthText": {"runs": [{"text": "4:01"}]}
                                      }
                                    }
                                  }
                                },
                                {
                                  "playlistPanelVideoRenderer": {
                                    "videoId": "seed1",
                                    "title": {"runs": [{"text": "Duplicate"}]}
                                  }
                                },
                                {"automixPreviewVideoRenderer": {}},
                                {
                                  "playlistPanelVideoRenderer": {
                                    "videoId": "third3",
                                    "title": {"runs": [{"text": "Third Song"}]},
                                    "shortBylineText": {"runs": [{"text": "Artist Three"}]},
                                    "lengthText": {"simpleText": "2:10"}
                                  }
                                }
                              ]
                            }
                          }
                        }
                      }
                    }
                  }]
                }
              }
            }
          }
        }
        """
        let radio = InnerTubeParser.parseRadio(Data(json.utf8))
        XCTAssertEqual(radio.tracks.map(\.videoId), ["seed1", "next2", "third3"])
        let first = try XCTUnwrap(radio.tracks.first)
        XCTAssertEqual(first.title, "First Song")
        XCTAssertEqual(first.artist, "Artist One")
        XCTAssertEqual(first.durationSeconds, 225)
        XCTAssertEqual(first.thumbnailURL?.absoluteString, "https://example.com/a.jpg")
        XCTAssertEqual(radio.tracks[1].artist, "Artist Two")
        XCTAssertEqual(radio.tracks[1].durationSeconds, 241)
        XCTAssertEqual(radio.tracks[2].durationSeconds, 130)
    }

    func testParseRadioEmptyOnUnrelatedJSON() {
        let radio = InnerTubeParser.parseRadio(Data("{}".utf8))
        XCTAssertTrue(radio.tracks.isEmpty)
        XCTAssertNil(radio.continuation)
    }

    func testParseRadioContinuation() {
        let json = """
        {
          "playlistPanelContinuation": {
            "contents": [
              {"playlistPanelVideoRenderer": {"videoId": "n1", "title": {"runs": [{"text": "Next Song"}]}}}
            ],
            "continuations": [
              {"nextRadioContinuationData": {"continuation": "TOKEN123"}}
            ]
          }
        }
        """
        let radio = InnerTubeParser.parseRadio(Data(json.utf8))
        XCTAssertEqual(radio.tracks.map(\.videoId), ["n1"])
        XCTAssertEqual(radio.continuation, "TOKEN123")
    }

    // MARK: - Search suggestions

    func testParseSearchSuggestions() throws {
        let json = """
        {"contents": [{"searchSuggestionsSectionRenderer": {"contents": [
          {"searchSuggestionRenderer": {"suggestion": {"runs": [{"text": "kora "}, {"text": "kagaz"}]}}},
          {"searchSuggestionRenderer": {"suggestion": {"runs": [{"text": "kora kagaz"}]}}},
          {"searchSuggestionRenderer": {"suggestion": {"runs": [{"text": "kora "}, {"text": "kagaz"}]}}}
        ]}}]}
        """
        let suggestions = InnerTubeParser.parseSearchSuggestions(Data(json.utf8))
        XCTAssertEqual(suggestions, ["kora kagaz"])
        XCTAssertTrue(InnerTubeParser.parseSearchSuggestions(Data("not json".utf8)).isEmpty)
    }

    // MARK: - Account

    func testParseAccountInfo() throws {
        let json = """
        {"actions": [{"openPopupAction": {"popup": {"multiPageMenuRenderer": {"header": {"activeAccountHeaderRenderer": {"accountName": {"runs": [{"text": "Adithya"}]}, "email": {"runs": [{"text": "adithya@example.com"}]}, "accountPhoto": {"thumbnails": [{"url": "https://example.com/avatar.jpg", "width": 88, "height": 88}]}}}}}}}]}
        """
        let info = try XCTUnwrap(InnerTubeParser.parseAccountInfo(Data(json.utf8)))
        XCTAssertEqual(info.name, "Adithya")
        XCTAssertEqual(info.email, "adithya@example.com")
        XCTAssertEqual(info.avatarURL?.absoluteString, "https://example.com/avatar.jpg")
        XCTAssertNil(InnerTubeParser.parseAccountInfo(Data("{}".utf8)))
    }

    // MARK: - Explore / grids / navigation buttons

    func testParseHomeGridAndNavigationButtons() throws {
        let json = """
        {"contents": {"singleColumnBrowseResultsRenderer": {"tabs": [{"tabRenderer": {"content": {"sectionListRenderer": {"contents": [
          {"gridRenderer": {
            "header": {"gridHeaderRenderer": {"title": {"runs": [{"text": "Moods & moments"}]}}},
            "items": [{"musicNavigationButtonRenderer": {
              "buttonText": {"runs": [{"text": "Chill"}]},
              "clickCommand": {"browseEndpoint": {"browseId": "FEmusic_moods_and_genres_category", "params": "ggMPabc"}}
            }}]
          }},
          {"musicCarouselShelfRenderer": {
            "header": {"musicCarouselShelfBasicHeaderRenderer": {"title": {"runs": [{"text": "Moods & genres"}]}}},
            "contents": [{"musicNavigationButtonRenderer": {
              "buttonText": {"runs": [{"text": "Focus"}]},
              "clickCommand": {"browseEndpoint": {"browseId": "FEmusic_moods_and_genres_category", "params": "ggMPdef"}}
            }}]
          }}
        ]}}}}]}}}
        """
        let feed = try InnerTubeParser.parseHome(Data(json.utf8))
        XCTAssertEqual(feed.sections.count, 2)
        let first = feed.sections[0]
        XCTAssertEqual(first.title, "Moods & moments")
        guard case .link(let title, let browseId, let params) = first.items.first else {
            return XCTFail("expected link item")
        }
        XCTAssertEqual(title, "Chill")
        XCTAssertEqual(browseId, "FEmusic_moods_and_genres_category")
        XCTAssertEqual(params, "ggMPabc")
        XCTAssertEqual(feed.sections[1].title, "Moods & genres")
        XCTAssertEqual(feed.sections[1].items.count, 1)
    }

    // MARK: - Continuations

    func testCollectionParsesContinuationPageAndToken() throws {
        let json = """
        {
          "continuationContents": {
            "musicPlaylistShelfContinuation": {
              "contents": [{
                "musicResponsiveListItemRenderer": {
                  "navigationEndpoint": {"watchEndpoint": {"videoId": "cont1"}},
                  "flexColumns": [
                    {"musicResponsiveListItemFlexColumnRenderer": {"text": {"runs": [{"text": "More Song"}]}}},
                    {"musicResponsiveListItemFlexColumnRenderer": {"text": {"runs": [{"text": "Song"}, {"text": " • "}, {"text": "Singer"}, {"text": " • "}, {"text": "2:30"}]}}}
                  ]
                }
              }],
              "continuations": [{"nextContinuationData": {"continuation": "TOKEN2"}}]
            }
          }
        }
        """
        let page = try InnerTubeParser.parseCollection(Data(json.utf8))
        XCTAssertEqual(page.tracks.map(\.videoId), ["cont1"])
        XCTAssertEqual(page.tracks.first?.title, "More Song")
        XCTAssertEqual(page.continuation, "TOKEN2")
    }

    // MARK: - Playlist mutation helpers

    func testRawPlaylistIdStripsVL() {
        XCTAssertEqual(InnerTubeClient.rawPlaylistId("VLPLabc"), "PLabc")
        XCTAssertEqual(InnerTubeClient.rawPlaylistId("PLabc"), "PLabc")
        XCTAssertEqual(InnerTubeClient.rawPlaylistId("VL"), "")
    }

    func testPlaylistEditStatusCheck() {
        XCTAssertNoThrow(try InnerTubeClient.ensurePlaylistEditSucceeded(Data(#"{"status":"STATUS_SUCCEEDED"}"#.utf8)))
        XCTAssertNoThrow(try InnerTubeClient.ensurePlaylistEditSucceeded(Data("{}".utf8)))
        XCTAssertThrowsError(try InnerTubeClient.ensurePlaylistEditSucceeded(Data(#"{"status":"FAILED"}"#.utf8)))
    }
}
