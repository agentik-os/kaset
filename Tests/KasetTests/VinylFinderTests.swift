import Foundation
import Testing
@testable import Kaset

@Suite("Vinyl finder")
struct VinylFinderTests {
    @Test("Video titles split into artist and title without the noise")
    func videoTitles() {
        let first = VinylQueryParser.query(fromVideoTitle: "Ricardo Villalobos - Heike (Original Mix) [RV03]", channelName: "Some Uploader")
        #expect(first.artist == "Ricardo Villalobos")
        #expect(first.title == "Heike")

        let second = VinylQueryParser.query(fromVideoTitle: "Move D – Kunststoff [Official Audio]", channelName: nil)
        #expect(second.artist == "Move D")
        #expect(second.title == "Kunststoff")

        let third = VinylQueryParser.query(fromVideoTitle: "Phylyps Trak", channelName: "Basic Channel - Topic")
        #expect(third.artist == "Basic Channel")
        #expect(third.title == "Phylyps Trak")
    }

    @Test("Discogs search results map to pressings (synthetic fixture, not a real release)")
    func discogsSearch() throws {
        let syntheticReleaseID = 900_000_001
        let json = """
        {"pagination":{"items":1},"results":[{"id":\(syntheticReleaseID),"title":"Synthetic Artist - Synthetic Fixture Not A Real Release","year":"2003",
        "country":"Germany","format":["Vinyl","12\\"","33 ⅓ RPM","Vinyl"],"label":["Synthetic Label","Synthetic Label"],"catno":"SYN 001",
        "thumb":"https://i.discogs.com/thumb.jpg","uri":"/release/\(syntheticReleaseID)-Synthetic-Fixture",
        "community":{"have":812,"want":1904}}]}
        """
        let pressings = DiscogsParser.searchResults(from: Data(json.utf8))
        let pressing = try #require(pressings.first)
        #expect(pressing.id == syntheticReleaseID)
        #expect(pressing.labels == ["Synthetic Label"])
        #expect(pressing.formats == ["Vinyl", "12\"", "33 ⅓ RPM"])
        #expect(pressing.detailLine == "Synthetic Label · SYN 001 · 2003 · Germany")
        #expect(pressing.pageURL.absoluteString == "https://www.discogs.com/release/900000001-Synthetic-Fixture")
        #expect(pressing.marketplaceURL?.absoluteString == "https://www.discogs.com/sell/release/900000001")
        #expect(pressing.want == 1904)
    }

    @Test("Discogs marketplace stats read the lowest price and copies for sale")
    func discogsStats() {
        let stats = DiscogsParser.marketplaceStats(from: Data(#"{"lowest_price":{"value":24.5,"currency":"EUR"},"num_for_sale":7,"blocked_from_sale":false}"#.utf8))
        #expect(stats == DiscogsParser.MarketplaceStats(lowestPrice: 24.5, currency: "EUR", forSaleCount: 7))
        let none = DiscogsParser.marketplaceStats(from: Data(#"{"lowest_price":null,"num_for_sale":0}"#.utf8))
        #expect(none?.lowestPrice == nil)
        #expect(none?.forSaleCount == 0)
    }

    @Test("Hard Wax results give price, stock, label and catalogue number")
    func hardwax() throws {
        let html = """
        <div class="ps pv" id="record-52251"><div class="py fo"><div class="ae">
         <a href="/52251/ricardo-villalobos/heike/" class="an"><img class="aj" alt src="https://media.hardwax.com/images/52251a.jpg"></a></div>
         <nav class="rl"><ul class="fo"><li class="rk"><span class="qz rj ri"><span class="rf">12&quot;</span></span></li></ul></nav>
         <div id="item-52251" class="pz qn qf"><a class="qa" href="#add/52251" title="add"><span class="hr jz qm"></span><span class="ql">12&quot;</span> <span class="qq tv">€ 16</span></a></div>
         <div class="qu"><div class="qv"><a class title="Rawax" href="/label/rawax/">Rawax</a>
          <a title="Ricardo Villalobos: Heike" href="/52251/ricardo-villalobos/heike/">RV 03</a></div></div>
         <h2 class="rm"><span class="ro"><a class="rn" title="Ricardo Villalobos" href="/act/ricardo-villalobos/">Ricardo <b>Villalobos</b>:</a></span>
          <span class="ro"><span class="rp">Heike</span></span></h2>
        <div class="ps pv" id="record-11111"><div class="py fo">
         <a href="/11111/basic-channel/phylyps-trak/" class="an"></a>
         <div id="item-11111" class="pz qn qf"><span class="qp"><span class="hr kt"></span>&nbsp; out of stock</span><a class="wt" href="#notify/11111"></a></div>
         <h2 class="rm"><span class="ro"><a class="rn" title="Basic Channel" href="/act/basic-channel/">Basic Channel:</a></span>
          <span class="ro"><span class="rp">Phylyps Trak</span></span></h2>
        """
        let items = VinylShopParser.hardwax(html)
        #expect(items.count == 2)
        let heike = try #require(items.first?.offer)
        #expect(heike.artist == "Ricardo Villalobos")
        #expect(heike.title == "Heike")
        #expect(heike.label == "Rawax")
        #expect(heike.catalogNumber == "RV 03")
        #expect(heike.format == "12\"")
        #expect(heike.priceText == "€ 16")
        #expect(heike.isInStock == true)
        #expect(heike.url.absoluteString == "https://hardwax.com/52251/ricardo-villalobos/heike/")
        #expect(items.last?.offer.isInStock == false)
        #expect(items.last?.offer.priceText == nil)

        let matches = VinylShopParser.offers(items, for: VinylQuery(artist: "Ricardo Villalobos", title: "Heike"), limit: 5)
        #expect(matches.map(\.title) == ["Heike"])
    }

    @Test("Rush Hour results split format and catalogue, and the cart answer gives price and stock")
    func rushHour() throws {
        let html = """
        <div id="node-336838" class="node node-record view-mode-search_index card m-cover clearfix"  about="/record/vinyl/mondectro">
          <div class="group-left">
                <img typeof="foaf:Image" src="https://objectstore.true.nl/cover.jpg" width="185" height="185" alt="" />      </div>
          <div class="group-right"><div class="group-info-wrapper">
              <div class="field field-name-field-artist">RICARDO VILLALOBOS</div>
              <div class="field field-name-title">MONDECTRO</div>
              <div class="field field-name-field-label">RAWAX</div>
              <div class="group-inline-wrapper group-format-catalog">EU12'' (RV 11)</div>
              <a class="link-overlay" href="/record/vinyl/mondectro">Read more</a>
        </div></div></div>
        """
        let items = VinylShopParser.rushHour(html)
        let item = try #require(items.first)
        #expect(item.nid == "336838")
        #expect(item.offer.artist == "Ricardo Villalobos")
        #expect(item.offer.title == "Mondectro")
        #expect(item.offer.format == "EU12''")
        #expect(item.offer.catalogNumber == "RV 11")
        #expect(item.offer.url.absoluteString == "https://www.rushhour.nl/record/vinyl/mondectro")

        let cart = #"{"336838":"<div class=\"add-to-cart-fake-form-wrapper\"><div id=\"price-1\" class=\"price\"> € 17,50 </div> <a class=\"use-ajax button button-preorder\">Pre order</a></div>","139928":"<div><div class=\"price\"> € 12,99 </div> <span class=\"button button-secondary button-out-of-stock\">Out of stock</span></div>"}"#
        let fragments = VinylShopParser.rushHourCart(Data(cart.utf8))
        #expect(fragments["336838"] == VinylShopParser.CartFragment(priceText: "€ 17,50", isInStock: true))
        #expect(fragments["139928"] == VinylShopParser.CartFragment(priceText: "€ 12,99", isInStock: false))
    }

    @Test("Clone artist pages give stock and price per release")
    func clone() throws {
        let html = """
        <div class="release row normal no-gutter">
            <div class="coverimage col-xs-3 "><a href="https://clone.nl/item83985.html">
                <img width="140" height="140" loading="lazy" class="cover img-responsive" src="https://clone.nl/platen/artwork/large/plaatimage83075.jpg" alt=""></a></div>
            <div class="description col-xs-9">
                <h2><a title="Move+D" href="https://clone.nl/all/artist/Move+D">Move D </a></h2>
                <h3><a title="x" href="https://clone.nl/item83985.html">To The Disco &#039;77 </a></h3>
            </div>
            <table class="availability normal table" cellspacing="0"><tbody><tr>
            <td class="col-xs-2 nooverflow"><i class="glyphicon glyphicon-cd"></i>
                <span itemprop="material">12inch</span></td>
            <td class="col-xs-5"><a href="/all/label/All+That+Jelly">
                <span itemprop="recordLabel">All That Jelly</span></a>:
                <span itemprop="catalogNumber"><a href="/item83985.html">ATJ021</a></span></td>
            <td class="col-xs-2 status"><span class="hidden-xs">in stock</span></td>
            <td class="col-xs-3 align-right">
                <button class="btn btn-default btn-xs addtocart  addplaat83985" rel="83985" data-url="/cart/add/83985">
                    <i class="glyphicon glyphicon-shopping-cart"></i> &euro;&nbsp;16,99</button></td>
        </tr></tbody></table>
        """
        let offer = try #require(VinylShopParser.clone(html).first?.offer)
        #expect(offer.artist == "Move D")
        #expect(offer.title == "To The Disco '77")
        #expect(offer.label == "All That Jelly")
        #expect(offer.catalogNumber == "ATJ021")
        #expect(offer.format == "12inch")
        #expect(offer.priceText == "€ 16,99")
        #expect(offer.isInStock == true)
        #expect(VinylShopParser.cloneArtistURL("Move D")?.absoluteString == "https://clone.nl/all/artist/Move+D")
    }
}
