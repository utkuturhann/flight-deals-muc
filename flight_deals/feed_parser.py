from __future__ import annotations

from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
from typing import Any
from urllib.parse import urljoin
import xml.etree.ElementTree as ET


def _local_name(tag: str) -> str:
    return tag.rsplit("}", 1)[-1].lower()


def _text(element: ET.Element) -> str | None:
    value = "".join(element.itertext()).strip()
    return value or None


def _parse_datetime(value: str | None) -> datetime | None:
    if not value:
        return None

    try:
        parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        try:
            parsed = parsedate_to_datetime(value)
        except (TypeError, ValueError, OverflowError):
            return None

    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=timezone.utc)
    return parsed.astimezone(timezone.utc)


def _entry_value(entry: ET.Element, names: set[str]) -> str | None:
    for child in list(entry):
        if _local_name(child.tag) in names:
            if _local_name(child.tag) == "link":
                href = child.attrib.get("href")
                if href:
                    return href.strip()
            value = _text(child)
            if value:
                return value
    return None


def parse_feed(xml_data: bytes, source_url: str) -> list[dict[str, Any]]:
    """Parse RSS 2.0 or Atom entries into a normalized, non-price data shape.

    This parser deliberately does not infer a live ticket price. Feed entries
    are discovery leads; a current fare must be independently verified before
    it can become a deal candidate or be published.
    """
    try:
        root = ET.fromstring(xml_data)
    except ET.ParseError as exc:
        raise ValueError(f"Feed is not valid XML: {exc}") from exc

    entries = [
        node for node in root.iter()
        if _local_name(node.tag) in {"item", "entry"}
    ]

    results: list[dict[str, Any]] = []
    for entry in entries:
        title = _entry_value(entry, {"title"}) or "(untitled feed item)"
        link_value = _entry_value(entry, {"link"})
        link = urljoin(source_url, link_value) if link_value else None
        external_id = (
            _entry_value(entry, {"guid", "id"})
            or link
            or title
        )
        summary = _entry_value(
            entry, {"description", "summary", "encoded", "content"}
        )
        published = _entry_value(
            entry, {"pubdate", "published", "updated", "date"}
        )

        results.append(
            {
                "external_id": external_id,
                "title": title,
                "url": link,
                "summary": summary,
                "published_at": _parse_datetime(published),
                "raw_data": {
                    "title": title,
                    "link": link,
                    "summary": summary,
                    "published": published,
                },
            }
        )

    return results
