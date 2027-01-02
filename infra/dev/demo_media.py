"""Inject repository-owned synthetic media into local scenario SQL."""
import base64
from pathlib import Path


def with_demo_media_assets(sql: str, root: Path) -> str:
    media = root / "infra/dev/demo/media"
    replacements = {
        "__BTHWANI_DEMO_HOME_PARCELS_BASE64__": "home-parcels.jpg",
        "__BTHWANI_DEMO_HOME_RESERVATIONS_BASE64__": "home-reservations.jpg",
        "__BTHWANI_DEMO_HOME_MARKET_BASE64__": "home-market.jpg",
        "__BTHWANI_DEMO_BAKERY_OFFER_BASE64__": "bakery-offer.jpg",
        "__BTHWANI_DEMO_MARKET_OFFER_BASE64__": "market-offer.jpg",
        "__BTHWANI_DEMO_STORE_LOGO_BASE64__": "bakery-store-logo.png",
        "__BTHWANI_DEMO_STORE_COVER_BASE64__": "bakery-store-cover.jpg",
        "__BTHWANI_DEMO_RESERVATION_CHALET_BANNER_BASE64__": "reservation-chalet-banner.jpg",
        "__BTHWANI_DEMO_RESERVATION_HOTEL_BANNER_BASE64__": "reservation-hotel-banner.jpg",
        "__BTHWANI_DEMO_RESERVATION_REEL_BASE64__": "reservation-reel.mp4",
    }
    for token, name in replacements.items():
        encoded = base64.b64encode((media / name).read_bytes()).decode("ascii")
        sql = sql.replace(token, encoded)
    if any(token in sql for token in replacements):
        raise ValueError("Synthetic Store media fixture placeholder was not replaced")
    return sql
