"""Market routes for the compatibility service."""

from __future__ import annotations

import copy
import json
import secrets
from typing import Any
from service_common import (
    MARKET_GROUP_SIZE, ServiceError, _now, _positive_int, _query_int, _require_market_listing,
    _valid_island_id, _valid_monster, _valid_name,
)

# Compatibility policy. Expiration ends buying only, never the seller's
# ability to recover a monster. A missing timestamp permits recovery only.
LISTING_LIFETIME = 7 * 24 * 60 * 60


def _expires_at(listing: dict[str, Any]) -> int:
    created = listing.get("created_at")
    return created + LISTING_LIFETIME if type(created) is int and created >= 0 else 0


class MarketRoutes:
    def _market_rows(self, viewer: str, params: dict[str, list[str]]) -> list[dict[str, Any]]:
        rows = []
        now = _now()
        for item in self.state["listings"]:
            if not isinstance(item, dict) or item.get("status") not in ("active", "sold", "cancelled") \
                    or not _valid_name(item.get("seller")):
                raise ServiceError(409, "invalid_listing", "Stored market listing is invalid.")
            if item["status"] == "active" and item["seller"] != viewer:
                _require_market_listing(item)
                if now < _expires_at(item):
                    rows.append(item)
        species = _query_int(params, "species", -1)
        attribute = _query_int(params, "attr", 0)
        if species >= 0:
            rows = [item for item in rows if item["monster"]["species"] == species]
        elif attribute > 0:
            rows = [item for item in rows
                    if item["monster"]["species"] // MARKET_GROUP_SIZE == attribute - 1]
        sort = _query_int(params, "sort", 2)
        if sort in (0, 1):
            rows.sort(key=lambda item: item["price"], reverse=sort == 1)
        elif sort in (3, 4):
            rows.sort(key=lambda item: item["monster"]["level"], reverse=sort == 4)
        return rows

    def _market_page(self, viewer: str, params: dict[str, list[str]]) -> dict[str, Any]:
        rows = self._market_rows(viewer, params)
        page = max(1, _query_int(params, "page", 1))
        limit = min(20, max(1, _query_int(params, "limit", 5)))
        start = (page - 1) * limit
        listings = []
        for item in rows[start:start + limit]:
            seller = self.state["users"].get(item["seller"])
            if not isinstance(seller, dict) or not _valid_island_id(seller.get("island_id")):
                raise ServiceError(409, "invalid_listing", "Market seller has no valid public ID.")
            listings.append({**item, "seller_id": seller["island_id"], "expires_at": _expires_at(item)})
        return {"total": len(rows), "page": page, "limit": limit,
                "listings": listings}

    def _market_prices(self, viewer: str, params: dict[str, list[str]]) -> dict[str, Any]:
        attribute = max(1, _query_int(params, "attr", 1))
        prices: dict[int, int] = {}
        counts: dict[int, int] = {}
        for item in self._market_rows(viewer, {"attr": [str(attribute)]}):
            species = item["monster"]["species"]
            prices[species] = min(prices.get(species, item["price"]), item["price"])
            counts[species] = counts.get(species, 0) + 1
        return {"prices": [{"species": species, "price": price, "count": counts[species]}
                           for species, price in sorted(prices.items())]}

    def _market_mine(self, username: str, params: dict[str, list[str]]) -> dict[str, Any]:
        rows = []
        now = _now()
        for item in self.state["listings"]:
            if not isinstance(item, dict) or item.get("status") not in ("active", "sold", "cancelled") \
                    or not _valid_name(item.get("seller")):
                raise ServiceError(409, "invalid_listing", "Stored market listing is invalid.")
            if item["seller"] == username and item["status"] in ("active", "sold"):
                _require_market_listing(item)
                if not item.get("collected", False):
                    rows.append(item)
        page = max(1, _query_int(params, "page", 1))
        limit = min(20, max(1, _query_int(params, "limit", 6)))
        start = (page - 1) * limit
        listings = []
        for item in rows[start:start + limit]:
            if item["status"] == "sold":
                seller_id = self._user(username).get("island_id")
                if not _valid_island_id(seller_id):
                    raise ServiceError(409, "invalid_listing", "Market seller has no valid public ID.")
                listings.append({**item, "seller_id": seller_id})
            else:
                # Keep "active" for the original cancel/restore transaction.
                deadline = _expires_at(item)
                listings.append({**item, "expired": now >= deadline, "expires_at": deadline})
        return {"total": len(rows), "page": page, "limit": limit,
                "listings": listings}

    def _market_mutation(self, username: str, method: str, route: str,
                         body: dict[str, Any], key: str | None,
                         expected_service_id: str | None) -> tuple[int, dict[str, Any]]:
        return self._transactional_mutation(
            username, method, route, body, key, expected_service_id, "market_transactions",
            lambda: self._apply_market_mutation(username, method, route, body, key is not None))

    def _apply_market_mutation(self, username: str, method: str, route: str,
                               body: dict[str, Any], transactional: bool) -> tuple[int, dict[str, Any]]:
        if route == "/market" and method == "POST":
            monster = body.get("monster")
            if not _valid_monster(monster) or len(json.dumps(monster)) > 16_384:
                raise ServiceError(400, "invalid_listing", "monster does not match the save format.")
            price = _positive_int(body.get("price"), "price", 1_000_000)
            listing = {"id": secrets.token_hex(8), "seller": username, "monster": monster,
                       "price": price, "status": "active", "created_at": _now()}
            self.state["listings"].append(listing)
            return 201, {"listing": listing}

        part = route.removeprefix("/market/")
        buying = method == "POST" and part.endswith(":buy")
        collecting = method == "POST" and part.endswith(":collect")
        if not (buying or collecting or method == "DELETE"):
            raise ServiceError(404, "not_found", "Route not found.")
        listing_id = part
        if buying or collecting:
            listing_id = part.rsplit(":", 1)[0]
        listing = next((item for item in self.state["listings"]
                        if isinstance(item, dict) and item.get("id") == listing_id), None)
        if listing is None:
            raise ServiceError(404, "listing_missing", "Market listing not found.")
        _require_market_listing(listing)
        if method == "DELETE":
            if listing["seller"] != username:
                raise ServiceError(403, "not_owner", "Only the seller can cancel this listing.")
            if listing["status"] != "active":
                raise ServiceError(409, "listing_closed", "This listing is no longer active.")
            listing["status"] = "cancelled"
        elif collecting:
            if listing["seller"] != username:
                raise ServiceError(403, "not_owner", "Only the seller can collect this listing.")
            if listing["status"] != "sold":
                raise ServiceError(409, "listing_closed", "This listing has not been sold.")
            if listing.get("collected"):
                raise ServiceError(409, "already_collected", "This listing was already collected.")
            listing["collected"] = True
            # The client credits the full price. Also cover older uncollected sales.
            listing["fee"] = 0
            listing["proceeds"] = listing["price"]
        else:
            if listing["seller"] == username:
                raise ServiceError(400, "self_purchase", "You cannot buy your own listing.")
            now = _now()
            if listing["status"] != "active" or now >= _expires_at(listing):
                raise ServiceError(409, "listing_closed", "This listing is no longer active.")
            if transactional and (type(body.get("expected_price")) is not int or
                                  body["expected_price"] != listing["price"]):
                raise ServiceError(409, "price_changed", "Market listing price does not match.")
            listing["status"] = "sold"
            listing["buyer"] = username
            listing["sold_at"] = now
        return 200, {"listing": listing}

    def _request_market(
            self, method: str, route: str, body: dict[str, Any], username: str,
            user: dict[str, Any], params: dict[str, list[str]], parts: list[str],
            idempotency_key: str | None, expected_service_id: str | None
            ) -> tuple[int, dict[str, Any]] | None:
        if route == "/market" and method == "GET":
            return 200, self._market_page(username, params)

        if route == "/market/prices" and method == "GET":
            return 200, self._market_prices(username, params)

        if route == "/market/mine" and method == "GET":
            return 200, self._market_mine(username, params)

        if len(parts) == 3 and parts[:2] == ["market", "transactions"] and method == "GET":
            transaction = self.state.get("market_transactions", {}).get(username, {}).get(parts[2])
            if transaction is None:
                raise ServiceError(404, "transaction_missing", "Market transaction not found.")
            return 200, copy.deepcopy(transaction)

        if (route == "/market" and method == "POST") or \
                (len(parts) == 2 and parts[0] == "market" and method in ("POST", "DELETE")):
            return self._market_mutation(
                username, method, route, body, idempotency_key, expected_service_id)
        return None
