"""N047 compatibility rules. No original server fee or TTL is known."""
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from server import Service


class MarketPolicyTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.service = Service(self.root)
        self.seller = self.account("seller")
        self.buyer = self.account("buyer")
        self.start = 1_800_000_000
        self.end = self.start + 7 * 24 * 3600
        self.monster = {"species": 7, "level": 5, "nativeArguments": [7, 5, 0, -1, 0]}
        with patch("service_market._now", return_value=self.start):
            status, result = self.service.request("POST", "/market",
                                                  {"monster": self.monster, "price": 25}, self.seller)
        self.assertEqual(status, 201)
        self.route = "/market/" + result["listing"]["id"]

    def account(self, name, action="register"):
        _, account = self.service.request("POST", "/auth/" + action,
                                          {"username": name, "password": "safe-test-pass"}, None)
        return account["token"]

    def transact(self, token, suffix, key):
        status, receipt = self.service.request(
            "POST" if suffix else "DELETE", self.route + suffix,
            {"expected_price": 25} if suffix == ":buy" else {}, token,
            idempotency_key=key * 32, expected_service_id=self.service.state["service_id"])
        return status, receipt["result"]

    def test_expired_sale_is_hidden_but_recoverable(self):
        with patch("service_market._now", return_value=self.end - 1):
            self.assertEqual(self.service.request("GET", "/market", {}, self.buyer)[1]["total"], 1)
        self.service = Service(self.root)
        self.seller = self.account("seller", "login")
        self.buyer = self.account("buyer", "login")
        with patch("service_market._now", return_value=self.end):
            self.assertEqual(self.service.request("GET", "/market", {}, self.buyer)[1]["total"], 0)
            self.assertEqual(self.service.request("GET", "/market/prices", {}, self.buyer)[1]["prices"], [])
            status, rejection = self.transact(self.buyer, ":buy", "a")
            self.assertEqual((status, rejection["error"]), (409, "listing_closed"))
            mine = self.service.request("GET", "/market/mine", {}, self.seller)[1]["listings"][0]
            self.assertEqual((mine["status"], mine["expired"], mine["expires_at"]),
                             ("active", True, self.end))
            self.assertEqual(self.transact(self.buyer, "", "b")[0], 403)
            cancelled = self.transact(self.seller, "", "c")
            self.assertEqual(cancelled[0], 200)
            self.assertEqual(cancelled[1]["listing"]["monster"], self.monster)
            self.assertEqual(self.transact(self.seller, "", "c"), cancelled)
            self.assertEqual(self.transact(self.seller, "", "d")[0], 409)

    def test_no_fee_and_sold_proceeds_remain_collectible(self):
        with patch("service_market._now", return_value=self.end - 1):
            bought = self.transact(self.buyer, ":buy", "a")
            self.assertEqual(bought[0], 200)
        with patch("service_market._now", return_value=self.end + 1):
            self.assertEqual(self.transact(self.buyer, ":buy", "a"), bought)
            collected = self.transact(self.seller, ":collect", "b")
            self.assertEqual(collected[0], 200)
            listing = collected[1]["listing"]
            self.assertEqual((listing["price"], listing["fee"], listing["proceeds"]), (25, 0, 25))
            self.assertEqual(self.transact(self.seller, ":collect", "b"), collected)
            self.assertEqual(self.transact(self.seller, ":collect", "c")[0], 409)
