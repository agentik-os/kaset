import Foundation
import Testing
@testable import Kaset

@Suite("Bandcamp links", .tags(.parser))
struct BandcampLinksParserTests {
    @Test("Album tags keep their Bandcamp slug from the href")
    func tagLinks() {
        let html = """
        <div class="tralbumData tralbum-tags tralbum-tags-nu">
            <a class="tag" href="https://bandcamp.com/discover/deep-house?from=tralbum&artist=2123840348"
                >deep house</a>
            <a class="tag" href="https://bandcamp.com/discover/drum-bass?from=tralbum&artist=2123840348"
                >drum &amp; bass</a>
            <a class="tag" href="https://bandcamp.com/discover/r-b-soul?from=tralbum&artist=2123840348"
                >r&amp;b/soul</a>
            <a class="tag" href="https://bandcamp.com/discover/new-york?from=tralbum&artist=2123840348"
                >New York</a>
            <a class="tag" href="https://bandcamp.com/discover/deep-house?from=tralbum&artist=2123840348"
                >deep house</a>
            <a class="tag" href="/tag/minimal">minimal</a>
            <a class="tag" href="">Hip-Hop/Rap</a>
        </div>
        """
        let tags = BandcampLinksParser.tagLinks(fromHTML: html)
        #expect(tags.map(\.slug) == ["deep-house", "drum-bass", "r-b-soul", "new-york", "minimal", "hip-hop-rap"])
        #expect(tags.map(\.name) == ["deep house", "drum & bass", "r&b/soul", "New York", "minimal", "Hip-Hop/Rap"])
        #expect(tags.first?.id == "deep-house")
    }

    @Test(
        "normalizedTag builds the slugs discover_web accepts",
        arguments: [
            ("drum & bass", "drum-bass"),
            ("R&B/Soul", "r-b-soul"),
            ("hip-hop/rap", "hip-hop-rap"),
            ("São Paulo", "são-paulo"),
            ("deep house", "deep-house"),
            ("  nu disco ", "nu-disco"),
            ("drum-bass", "drum-bass"),
            ("r-b-soul", "r-b-soul"),
            ("nu-disco", "nu-disco"),
        ]
    )
    func normalizedTag(input: String, expected: String) {
        #expect(BandcampParser.normalizedTag(input) == expected)
        #expect(BandcampParser.normalizedTag(expected) == expected)
    }

    @Test("Label rosters list each artist with a clean URL, picture and location")
    func labelArtists() throws {
        let html = """
        <ol class="artists-grid">
        <li class='artists-grid-item odd'
             data-item-id='1247651851'>

                <a href='https://green-house.bandcamp.com?label=1560012315&amp;tab=artists'>
                    <div class="artists-grid-pic art">
                                <img src="https://f4.bcbits.com/img/0042831929_36.jpg" alt="" />
                    </div>
                    <div class="artists-grid-name">Green-House</div>
                </a>
            <div class="artists-grid-location secondaryText">Los Angeles, California</div>
        </li><li class='artists-grid-item '
            data-bind="css: { 'no-art': !imageUrl() }" data-item-id='2511071802'>
                <a href='https://matthewdear.bandcamp.com?label=1560012315&amp;tab=artists'>
                    <div class="artists-grid-pic art">
                        <img src="/img/43.gif" data-original="https://f4.bcbits.com/img/0036075479_36.jpg" alt="" class="lazy" />
                    </div>
                    <div class="artists-grid-name">Matthew Dear</div>
                </a>
            <div class="artists-grid-location secondaryText">Detroit, Michigan</div>
        </li><li class='artists-grid-item odd'
             data-item-id='2444076357'>
                <a href='https://shop.christopherwillits.com?label=1560012315&amp;tab=artists'>
                    <div class="artists-grid-pic art">
                        <img src="/img/43.gif" alt="" />
                    </div>
                    <div class="artists-grid-name">Christopher Willits</div>
                </a>
            <div class="artists-grid-location secondaryText">San Francisco</div>
        </li><li class='artists-grid-item '
             data-item-id='1247651851'>
                <a href='https://green-house.bandcamp.com?label=1560012315&amp;tab=artists'>
                    <div class="artists-grid-name">Green-House</div>
                </a>
        </li><li class='artists-grid-item '
             data-item-id='99'>
                <div class="artists-grid-name">No link</div>
        </li>
        </ol>
        """
        let artists = BandcampLinksParser.labelArtists(fromHTML: html)
        #expect(artists.map(\.title) == ["Green-House", "Matthew Dear", "Christopher Willits"])

        let first = try #require(artists.first)
        #expect(first.id == "roster-1247651851")
        #expect(first.kind == .band)
        #expect(first.url.absoluteString == "https://green-house.bandcamp.com")
        #expect(first.artURL?.absoluteString == "https://f4.bcbits.com/img/0042831929_23.jpg")
        #expect(first.subtitle == "Los Angeles, California")
        #expect(first.tralbumKey == "b1247651851")

        #expect(artists[1].artURL?.absoluteString == "https://f4.bcbits.com/img/0036075479_23.jpg")
        #expect(artists[2].url.absoluteString == "https://shop.christopherwillits.com")
        #expect(artists[2].artURL == nil)
        #expect(artists[2].route == .band(artists[2].url))
    }

    @Test("Band pages read is_label from data-band")
    func bandIsLabel() throws {
        let root = try #require(URL(string: "https://ghostly.bandcamp.com"))
        let label = """
        <meta property="og:site_name" content="Ghostly International">
        <div data-band="{&quot;id&quot;:1,&quot;is_label&quot;:true}"></div>
        """
        let labelBand = try #require(BandcampParser.band(fromHTML: label, root: root))
        #expect(labelBand.isLabel)
        #expect(labelBand.bandID == 1)

        let artist = """
        <meta property="og:site_name" content="Green-House">
        <div data-band="{&quot;id&quot;:2,&quot;is_label&quot;:false}"></div>
        """
        #expect(try #require(BandcampParser.band(fromHTML: artist, root: root)).isLabel == false)

        let bare = #"<meta property="og:site_name" content="Somebody">"#
        #expect(try #require(BandcampParser.band(fromHTML: bare, root: root)).isLabel == false)
    }
}
