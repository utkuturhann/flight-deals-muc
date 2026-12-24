from flight_deals.feed_parser import parse_feed


def test_parse_rss_item_and_resolve_relative_link():
    xml = b"""<?xml version="1.0"?>
    <rss version="2.0"><channel>
      <item>
        <title>Munich to Lisbon deal</title>
        <link>/deals/lisbon</link>
        <guid>deal-123</guid>
        <description>Example feed item</description>
        <pubDate>Thu, 24 Dec 2026 10:00:00 GMT</pubDate>
      </item>
    </channel></rss>"""

    items = parse_feed(xml, "https://example.test/feed.xml")

    assert len(items) == 1
    assert items[0]["external_id"] == "deal-123"
    assert items[0]["url"] == "https://example.test/deals/lisbon"
    assert items[0]["published_at"].isoformat() == "2026-12-24T10:00:00+00:00"


def test_parse_atom_feed():
    xml = b"""<?xml version="1.0"?>
    <feed xmlns="http://www.w3.org/2005/Atom">
      <entry>
        <id>tag:example.test,2026:1</id>
        <title>Example destination</title>
        <link href="https://example.test/story/1" rel="alternate" />
        <updated>2026-12-24T10:00:00Z</updated>
        <summary>Not a verified fare.</summary>
      </entry>
    </feed>"""

    items = parse_feed(xml, "https://example.test/feed")

    assert len(items) == 1
    assert items[0]["external_id"] == "tag:example.test,2026:1"
    assert items[0]["url"] == "https://example.test/story/1"
    assert items[0]["summary"] == "Not a verified fare."


def test_invalid_xml_is_reported():
    try:
        parse_feed(b"<rss>", "https://example.test/feed")
    except ValueError as exc:
        assert "valid XML" in str(exc)
    else:
        raise AssertionError("Invalid XML should raise ValueError.")
