import contextlib
import http.client
import io
import json
import os
import tempfile
import threading
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from unittest.mock import patch
from server import Service, ServiceServer, ServiceError


def monster(species, level=5):
    return {"species": species, "level": level, "nativeArguments": [species, level, 0, -1, 0]}


class ServiceTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temporary = tempfile.TemporaryDirectory()
        cls.service = Service(Path(cls.temporary.name))
        cls.server = ServiceServer(("127.0.0.1", 0), cls.service)
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()
        cls.port = cls.server.server_port

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.thread.join(timeout=3)
        cls.temporary.cleanup()

    def request(self, method, path, body=None, token=None, transaction=None):
        connection = http.client.HTTPConnection("127.0.0.1", self.port, timeout=3)
        headers = {}
        encoded = None
        if body is not None:
            encoded = json.dumps(body).encode("utf-8")
            headers["Content-Type"] = "application/json"
        if token:
            headers["Authorization"] = "Bearer " + token
        if transaction is not None:
            headers["Idempotency-Key"] = transaction
            headers["X-Service-Id"] = self.service.state["service_id"]
        connection.request(method, "/api/v1" + path, encoded, headers)
        response = connection.getresponse()
        result = json.loads(response.read())
        status = response.status
        connection.close()
        return status, result

    def register(self, username):
        status, response = self.request("POST", "/auth/register",
                                        {"username": username, "password": "safe-test-pass"})
        self.assertEqual(status, 201)
        return response["token"]

    def test_island_summary_preserves_legacy_invalid_values(self):
        user = {
            "username": "legacy", "profile": {"display_name": "Legacy"},
            "island": {"snapshot": {"level": True, "experience": [1]},
                       "likes": 0, "visits": 0, "my_visits": 0},
        }
        summary = self.service._island_summary("12345678901", user)
        self.assertIsNone(summary["level"])
        self.assertIsNone(summary["experience"])
        user["island"]["snapshot"] = {"level": 7, "experience": [12, 40]}
        summary = self.service._island_summary("12345678901", user)
        self.assertEqual((summary["level"], summary["experience"]), (7, [12, 40]))

    def test_invalid_market_query_reports_error(self):
        token = self.register("invalid-query")
        status, response = self.request("GET", "/market?page=not-a-number", token=token)
        self.assertEqual(status, 400)
        self.assertEqual(response["error"], "invalid_input")
        self.assertIn("page", response["message"])

    def test_corrupt_password_record_reports_original_error(self):
        with self.assertRaisesRegex(RuntimeError, "Stored password record") as error:
            self.service._password_matches("secret", {"salt": "not-hex", "digest": "00"})
        self.assertIsInstance(error.exception.__cause__, ValueError)
        self.assertFalse(self.service._password_matches("secret", None))

    def test_unexpected_error_is_reported_by_http_server(self):
        error_log = io.StringIO()
        reported = threading.Event()
        handle_error = self.server.handle_error

        def capture_error(request, address):
            try:
                handle_error(request, address)
            finally:
                reported.set()

        with patch.dict(os.environ, {"BATTLEMONSTER_SERVICE_LOG": ""}), \
                patch.object(self.service, "request", side_effect=RuntimeError("original failure")), \
                patch.object(self.server, "handle_error", side_effect=capture_error), \
                contextlib.redirect_stderr(error_log):
            connection = http.client.HTTPConnection("127.0.0.1", self.port, timeout=3)
            try:
                connection.request("GET", "/api/v1/health")
                with self.assertRaises(http.client.RemoteDisconnected):
                    connection.getresponse()
                self.assertTrue(reported.wait(3))
            finally:
                connection.close()
        self.assertIn("RuntimeError: original failure", error_log.getvalue())

    def test_shared_service_disables_simulation_writes(self):
        with tempfile.TemporaryDirectory() as directory:
            service = Service(Path(directory), shared=True)
            status, account = service.request("POST", "/api/v1/auth/register",
                                              {"username": "shared_player",
                                               "password": "safe-test-pass"}, None)
            self.assertEqual(status, 201)
            token = account["token"]
            for path in ("/cash/test-credit", "/battles/records",
                         "/battles/matches", "/battles/matches/123"):
                with self.subTest(path=path):
                    with self.assertRaises(ServiceError) as caught:
                        service.request("POST", "/api/v1" + path, {}, token)
                    self.assertEqual(caught.exception.status, 403)
                    self.assertEqual(caught.exception.code, "shared_endpoint_disabled")
            status, result = service.request("PUT", "/api/v1/battles/team",
                                             {"team": [monster(49)]}, token)
            self.assertEqual(status, 200)
            self.assertTrue(result["registered"])

    def test_cors_allows_only_the_web_export_and_development_origins(self):
        for origin in ("https://qq768699531.github.io", "http://127.0.0.1:8060"):
            with self.subTest(origin=origin):
                connection = http.client.HTTPConnection("127.0.0.1", self.port, timeout=3)
                connection.request("OPTIONS", "/api/v1/health", headers={
                    "Origin": origin,
                    "Access-Control-Request-Method": "GET",
                    "Access-Control-Request-Headers": "content-type",
                })
                response = connection.getresponse()
                self.assertEqual(response.status, 204)
                self.assertEqual(response.getheader("Access-Control-Allow-Origin"), origin)
                self.assertIn("GET", response.getheader("Access-Control-Allow-Methods"))
                response.read()
                connection.close()

                connection = http.client.HTTPConnection("127.0.0.1", self.port, timeout=3)
                connection.request("GET", "/api/v1/health", headers={"Origin": origin})
                response = connection.getresponse()
                self.assertEqual(response.status, 200)
                self.assertEqual(response.getheader("Access-Control-Allow-Origin"), origin)
                response.read()
                connection.close()

        connection = http.client.HTTPConnection("127.0.0.1", self.port, timeout=3)
        connection.request("GET", "/api/v1/health",
                           headers={"Origin": "https://unlisted.example"})
        response = connection.getresponse()
        self.assertEqual(response.status, 200)
        self.assertIsNone(response.getheader("Access-Control-Allow-Origin"))
        response.read()
        connection.close()

    def test_health_and_capabilities_are_explicit_about_disabled_real_services(self):
        status, health = self.request("GET", "/health")
        self.assertEqual(status, 200)
        self.assertEqual(health["service"], "battlemonster-local")
        _, capabilities = self.request("GET", "/capabilities")
        self.assertEqual(capabilities["sms"], "disabled")
        self.assertEqual(capabilities["payment"], "simulated-only")
        self.assertIn("battle-lobbies", capabilities["features"])
        self.assertIn("friends", capabilities["features"])

    def test_native_time_request_requires_no_account_and_does_not_mutate_state(self):
        snapshot = json.dumps(self.service.state, sort_keys=True)
        status, response = self.request("GET", "/time")
        self.assertEqual(status, 200)
        self.assertIsInstance(response["server_time"], int)
        self.assertLessEqual(abs(response["server_time"] - int(time.time())), 2)
        self.assertEqual(json.dumps(self.service.state, sort_keys=True), snapshot)

    def test_authentication_and_accounts_are_isolated(self):
        alice = self.register("alice")
        bob = self.register("bob")
        self.assertEqual(self.request("GET", "/profile")[0], 401)
        self.assertEqual(self.request("GET", "/profile", token=bob)[1]["username"], "bob")
        self.assertEqual(self.request("PUT", "/saves/0", {"save": {"secret": 1}},
                                      token=alice)[0], 200)
        self.assertEqual(self.request("GET", "/saves/0", token=bob)[0], 404)
        self.assertEqual(self.request("POST", "/auth/login",
                                      {"username": "alice", "password": "wrong"})[0], 401)
        self.assertEqual(self.request("POST", "/auth/register",
                                      {"username": "ALICE", "password": "safe-test-pass"})[0], 409)

    def test_registration_reserves_the_save_id(self):
        body = {"username": "save_id_owner", "password": "safe-test-pass",
                "island_id": "01123456789"}
        status, response = self.request("POST", "/auth/register", body)
        self.assertEqual(status, 201)
        self.assertEqual(response["user"]["island_id"], body["island_id"])
        self.assertEqual(self.request("GET", "/island", token=response["token"])[1]["id"],
                         body["island_id"])
        body["username"] = "save_id_duplicate"
        status, response = self.request("POST", "/auth/register", body)
        self.assertEqual((status, response["error"]), (409, "island_id_taken"))
        body["island_id"] = "bad"
        status, response = self.request("POST", "/auth/register", body)
        self.assertEqual((status, response["error"]), (400, "invalid_island_id"))

    def test_save_id_alone_selects_or_creates_server_data(self):
        with tempfile.TemporaryDirectory() as directory:
            service = Service(Path(directory))
            first = "01255993228"
            second = "01345678912"
            _, account = service.request("POST", "/auth/save-id", {"island_id": first}, None)
            service.request("PUT", "/profile", {"display_name": "first"}, account["token"])
            _, other = service.request("POST", "/auth/save-id", {"island_id": second}, None)
            self.assertNotEqual(other["user"]["profile"]["display_name"], "first")
            service = Service(Path(directory))
            _, reopened = service.request("POST", "/auth/save-id", {"island_id": first}, None)
            self.assertEqual(reopened["user"]["island_id"], first)
            self.assertEqual(reopened["user"]["profile"]["display_name"], "first")
            self.assertEqual(set(service.state["users"]), {first, second})
            with self.assertRaises(ServiceError) as caught:
                service.request("POST", "/auth/save-id", {"island_id": "invalid"}, None)
            self.assertEqual(caught.exception.code, "invalid_island_id")

    def test_save_id_does_not_bind_legacy_account_with_same_public_id(self):
        with tempfile.TemporaryDirectory() as directory:
            service = Service(Path(directory))
            island_id = "01255993228"
            _, legacy = service.request("POST", "/auth/register", {
                "username": "legacy_owner", "password": "safe-test-pass", "island_id": island_id,
            }, None)
            service.request("PUT", "/profile", {"display_name": "legacy"}, legacy["token"])
            _, current = service.request("POST", "/auth/save-id", {"island_id": island_id}, None)
            self.assertEqual(current["user"]["username"], island_id)
            self.assertNotEqual(current["user"]["profile"]["display_name"], "legacy")
            service = Service(Path(directory))
            self.assertEqual(service._find_by_island_id(island_id)["username"], island_id)
            self.assertEqual(service.state["users"]["legacy_owner"]["island_id"], island_id)

    def test_save_id_relocates_legacy_account_with_same_username(self):
        with tempfile.TemporaryDirectory() as directory:
            service = Service(Path(directory))
            save_id = "01255993228"
            _, legacy = service.request("POST", "/auth/register", {
                "username": save_id, "password": "safe-test-pass",
            }, None)
            _, peer = service.request("POST", "/auth/register", {
                "username": "peer", "password": "safe-test-pass",
            }, None)
            service.request("PUT", "/profile", {"display_name": "legacy"}, legacy["token"])
            service.state["listings"].append({
                "id": "a" * 16, "seller": save_id, "monster": monster(4),
                "price": 25, "status": "active",
            })
            service.state["matches"].append({
                "id": "b" * 16, "players": [save_id, "peer"], "results": {save_id: "win"},
            })
            service.state["users"]["peer"]["friends"].append(save_id)
            service.state["market_transactions"] = {save_id: {
                "c" * 32: {"fingerprint": "d" * 64, "status": 200, "payload": {}},
            }}
            _, current = service.request("POST", "/auth/save-id", {"island_id": save_id}, None)
            relocated = service.authenticate(legacy["token"])
            self.assertNotEqual(relocated, save_id)
            self.assertEqual(service.request("GET", "/profile", {}, legacy["token"])[1]
                             ["profile"]["display_name"], "legacy")
            self.assertNotEqual(current["user"]["profile"]["display_name"], "legacy")
            self.assertEqual(service.state["listings"][0]["seller"], relocated)
            self.assertEqual(service.state["matches"][0]["players"][0], relocated)
            self.assertIn(relocated, service.state["matches"][0]["results"])
            self.assertEqual(service.state["users"]["peer"]["friends"], [relocated])
            self.assertIn(relocated, service.state["market_transactions"])
            self.assertEqual(service.request("GET", "/market/mine", {}, current["token"])[1]
                             ["listings"], [])
            service = Service(Path(directory))
            _, reopened = service.request("POST", "/auth/save-id", {"island_id": save_id}, None)
            self.assertEqual(reopened["user"]["username"], save_id)
            self.assertEqual(service.state["users"][relocated]["profile"]["display_name"], "legacy")

    def test_legacy_relocation_rolls_back_if_persistence_fails(self):
        with tempfile.TemporaryDirectory() as directory:
            service = Service(Path(directory))
            save_id = "01255993228"
            _, legacy = service.request("POST", "/auth/register", {
                "username": save_id, "password": "safe-test-pass",
            }, None)
            before = json.dumps(service.state, sort_keys=True)
            with patch.object(service, "_persist", side_effect=OSError("write failed")):
                with self.assertRaises(OSError):
                    service.request("POST", "/auth/save-id", {"island_id": save_id}, None)
            self.assertEqual(json.dumps(service.state, sort_keys=True), before)
            self.assertEqual(service.authenticate(legacy["token"]), save_id)

    def test_save_slots_validate_range_and_survive_service_restart(self):
        token = self.register("saver")
        self.assertEqual(self.request("PUT", "/saves/2", {"save": {}}, token)[0], 400)
        self.assertEqual(self.request("PUT", "/saves/0", {"save": {"version": 1}}, token)[0], 200)
        replacement = Service(Path(self.temporary.name))
        login_status, login = replacement.request("POST", "/auth/login", {
            "username": "saver", "password": "safe-test-pass",
        }, None)
        self.assertEqual(login_status, 200)
        _, result = replacement.request("GET", "/saves/0", {}, login["token"])
        self.assertEqual(result["save"]["data"], {"version": 1})

    def test_mail_is_private_and_claimable(self):
        sender, recipient = self.register("sender"), self.register("recipient")
        _, sent = self.request("POST", "/mail", {
            "recipient": "recipient", "message": "A test gift",
            "gift": {"monster": {"species": 2}},
        }, sender)
        mail_id = sent["message"]["id"]
        self.assertEqual(self.request("POST", f"/mail/{mail_id}", token=recipient)[0], 200)
        self.assertEqual(self.request("GET", "/mail", token=recipient)[1]["messages"][0]["claimed"], True)
        self.assertEqual(self.request("POST", f"/mail/{mail_id}", token=sender)[0], 404)

    def test_mailbox_transactions_are_private_and_replay_after_restart(self):
        with tempfile.TemporaryDirectory() as directory:
            service = Service(Path(directory))
            _, sender = service.request("POST", "/api/v1/auth/register",
                                        {"username": "sender", "password": "safe-test-pass"}, None)
            _, recipient = service.request("POST", "/api/v1/auth/register",
                                           {"username": "recipient", "password": "safe-test-pass"}, None)
            sender_token, recipient_token = sender["token"], recipient["token"]
            recipient_id = service.state["users"]["recipient"]["island_id"]
            service_id = service.state["service_id"]
            gift = {"kind": "money", "amount": 42}
            body = {"recipient_id": recipient_id, "gift": gift}
            sent = service.request("POST", "/api/v1/mailbox", body, sender_token,
                                   idempotency_key="a" * 32, expected_service_id=service_id)
            self.assertEqual(sent[0], 201)
            self.assertEqual(service.request("POST", "/api/v1/mailbox", body, sender_token,
                                             idempotency_key="a" * 32,
                                             expected_service_id=service_id), sent)
            mail_id = sent[1]["result"]["message"]["id"]
            self.assertEqual(service.request("GET", "/api/v1/mailbox", {}, sender_token)[1]["messages"], [])
            path = f"/api/v1/mailbox/{mail_id}/claim"
            claim = service.request("POST", path, {"gift": gift}, recipient_token,
                                    idempotency_key="b" * 32, expected_service_id=service_id)
            self.assertEqual(claim[0], 200)
            self.assertEqual(service.request("GET", "/api/v1/mailbox", {}, recipient_token)[1]["messages"], [])
            service = Service(Path(directory))
            _, logged_in = service.request("POST", "/api/v1/auth/login",
                                           {"username": "recipient", "password": "safe-test-pass"}, None)
            self.assertEqual(service.request("POST", path, {"gift": gift}, logged_in["token"],
                                             idempotency_key="b" * 32,
                                             expected_service_id=service_id), claim)
            duplicate = service.request("POST", path, {"gift": gift}, logged_in["token"],
                                        idempotency_key="c" * 32, expected_service_id=service_id)
            self.assertEqual(duplicate[0], 404)

    def test_mailbox_quarantines_legacy_and_requires_matching_gift(self):
        sender, recipient = self.register("mail_v2_sender"), self.register("mail_v2_recipient")
        self.request("POST", "/mail", {"recipient": "mail_v2_recipient", "gift": {"money": 999}}, sender)
        recipient_id = self.service.state["users"]["mail_v2_recipient"]["island_id"]
        gift = {"kind": "item", "id": 1001, "quantity": 1}
        body = {"recipient_id": recipient_id, "gift": gift}
        self.assertEqual(self.request("POST", "/mailbox", body, sender)[0], 400)
        status, sent = self.request("POST", "/mailbox", body, sender, "d" * 32)
        self.assertEqual(status, 201)
        _, mailbox = self.request("GET", "/mailbox", token=recipient)
        self.assertEqual((len(mailbox["messages"]), mailbox["quarantined"]), (1, 1))
        path = "/mailbox/" + sent["result"]["message"]["id"] + "/claim"
        self.assertEqual(self.request("POST", path,
                                      {"gift": {"kind": "money", "amount": 1}},
                                      recipient, "e" * 32)[0], 409)
        self.assertEqual(len(self.request("GET", "/mailbox", token=recipient)[1]["messages"]), 1)
        path = path.removesuffix("/claim") + "/delete"
        removed = self.request("POST", path, {}, recipient, "f" * 32)
        self.assertEqual(removed[0], 200)
        self.assertEqual(self.request("POST", path, {}, recipient, "f" * 32), removed)
        self.assertEqual(self.request("GET", "/mailbox", token=recipient)[1]["messages"], [])

    def test_daily_gift_wraps_at_local_noon(self):
        # Battle_Drop_FRIEND:8–15. This account selects row 25 on day 24.
        for hour, minute, expected in [(11, 59, {"kind": "money", "amount": 3000}),
                                       (12, 0, {"kind": "item", "id": 1003, "quantity": 10})]:
            now = time.mktime((2025, 1, 24, hour, minute, 0, 0, 0, -1))
            with patch("service_mail._now", return_value=now):
                self.assertEqual(self.service._daily_mail_gift({"island_id": "01123456789"})["gift"], expected)

    def test_rejected_daily_gift_remains_available(self):
        sender = self.register("rejected_daily_sender")
        with patch("service_mail._now", return_value=1750000000):
            _, present = self.request("GET", "/mailbox/present", token=sender)
            body = {"recipient_id": "01111112222", "gift": present["gift"], "present_day": present["day"]}
            self.assertEqual(self.request("POST", "/mailbox", body, sender, "3" * 32)[0], 404)
            self.assertEqual(self.request("GET", "/mailbox/present", token=sender)[1], present)
            self.assertTrue(present["available"])

    def test_daily_mail_present_is_once_per_day_and_retryable(self):
        sender, recipient = self.register("daily_mail_sender"), self.register("daily_mail_recipient")
        recipient_id = self.service.state["users"]["daily_mail_recipient"]["island_id"]
        _, present = self.request("GET", "/mailbox/present", token=sender)
        body = {"recipient_id": recipient_id, "gift": present["gift"],
                "present_day": present["day"]}
        sent = self.request("POST", "/mailbox", body, sender, "1" * 32)
        self.assertEqual(sent[0], 201)
        self.assertEqual(self.request("POST", "/mailbox", body, sender, "1" * 32), sent)
        self.assertFalse(self.request("GET", "/mailbox/present", token=sender)[1]["available"])
        self.assertEqual(self.request("POST", "/mailbox", body, sender, "2" * 32)[0], 409)
        self.assertEqual(len(self.request("GET", "/mailbox", token=recipient)[1]["messages"]), 1)

    def test_paid_monster_claim_queues_payment_once(self):
        sender, recipient = self.register("paid_sender"), self.register("paid_recipient")
        recipient_id = self.service.state["users"]["paid_recipient"]["island_id"]
        gift = {"kind": "monster", "monster": {
            "species": 2, "level": 5, "nativeArguments": [2, 5, 0, 0, 0]}}
        sent = self.request("POST", "/mailbox",
                            {"recipient_id": recipient_id, "gift": gift, "price": 20000},
                            sender, "1" * 32)
        self.assertEqual(sent[0], 201)
        path = "/mailbox/" + sent[1]["result"]["message"]["id"] + "/claim"
        self.assertEqual(self.request("POST", path, {"gift": gift}, recipient, "2" * 32)[0], 409)
        self.assertEqual(self.request("GET", "/mailbox", token=sender)[1]["messages"], [])
        claim = self.request("POST", path, {"gift": gift, "price": 20000}, recipient, "3" * 32)
        self.assertEqual(claim[0], 200)
        self.assertEqual(self.request("POST", path, {"gift": gift, "price": 20000},
                                      recipient, "3" * 32), claim)
        payments = self.request("GET", "/mailbox", token=sender)[1]["messages"]
        self.assertEqual(len(payments), 1)
        self.assertEqual(payments[0]["gift"], {"kind": "money", "amount": 20000})
        self.assertEqual(self.request("GET", "/mailbox", token=recipient)[1]["messages"], [])
        restarted = Service(Path(self.temporary.name))
        _, logged_in = restarted.request("POST", "/api/v1/auth/login",
                                        {"username": "paid_recipient", "password": "safe-test-pass"}, None)
        replay = restarted.request("POST", "/api/v1" + path, {"gift": gift, "price": 20000},
                                   logged_in["token"], idempotency_key="3" * 32,
                                   expected_service_id=restarted.state["service_id"])
        self.assertEqual(replay, claim)
        self.assertEqual(len(restarted.state["users"]["paid_sender"]["mailbox"]), 1)

    def test_market_seller_id_for_save_and_missing_account(self):
        seller_id = "01987654321"
        _, account = self.request("POST", "/auth/save-id", {"island_id": seller_id})
        buyer = self.register("seller_id_buyer")
        _, created = self.request("POST", "/market",
                                  {"monster": monster(4), "price": 25}, account["token"])
        listing_id = created["listing"]["id"]
        rows = self.request("GET", "/market", token=buyer)[1]["listings"]
        row = next(item for item in rows if item["id"] == listing_id)
        self.assertEqual((row["seller"], row["seller_id"]), (seller_id, seller_id))
        account_record = self.service.state["users"][seller_id]
        try:
            account_record["island_id"] = "invalid"
            status, response = self.request("GET", "/market", token=buyer)
            self.assertEqual((status, response["error"]), (409, "invalid_listing"))
        finally:
            account_record["island_id"] = seller_id
        self.assertEqual(self.request("DELETE", f"/market/{listing_id}", token=account["token"])[0], 200)

    def test_market_listings_filters_pages_cancel_collect(self):
        seller, buyer = self.register("seller"), self.register("buyer")
        # 上架：monster 原样保存、价格校验；自己的挂单不进购买列表。
        _, created = self.request("POST", "/market",
                                  {"monster": monster(4, 7), "price": 25}, seller)
        listing_id = created["listing"]["id"]
        self.assertEqual(self.request("POST", "/market",
                                      {"monster": monster(4), "price": 0}, seller)[0], 400)
        self.assertEqual(self.request("GET", "/market", token=seller)[1]["total"], 0)
        _, page = self.request("GET", "/market", token=buyer)
        self.assertEqual(page["total"], 1)
        self.assertEqual(page["listings"][0]["monster"]["level"], 7)
        self.assertEqual(page["listings"][0]["seller"], "seller")
        self.assertEqual(page["listings"][0]["seller_id"],
                         self.service.state["users"]["seller"]["island_id"])
        self.assertNotIn("seller_id", self.service.state["listings"][-1])
        # 属性／种族筛选与每种族可购买的在售数量。
        self.assertEqual(self.request("GET", "/market?attr=1", token=buyer)[1]["total"], 1)
        self.assertEqual(self.request("GET", "/market?attr=2", token=buyer)[1]["total"], 0)
        self.assertEqual(self.request("GET", "/market?species=4", token=buyer)[1]["total"], 1)
        prices = self.request("GET", "/market/prices?attr=1", token=buyer)[1]["prices"]
        self.assertEqual(prices, [{"species": 4, "price": 25, "count": 1}])
        # 只有卖家能取消；取消后不再出现在「我的出售」。
        self.assertEqual(self.request("DELETE", f"/market/{listing_id}", token=buyer)[0], 403)
        self.assertEqual(self.request("DELETE", f"/market/{listing_id}", token=seller)[0], 200)
        self.assertEqual(self.request("GET", "/market/mine", token=seller)[1]["total"], 0)
        # 重新上架 → 买家买下 → 卖家看到已售，货款只能收一次。
        _, again = self.request("POST", "/market",
                                {"monster": monster(4, 3), "price": 25}, seller)
        listing = again["listing"]["id"]
        self.assertEqual(self.request("GET", "/market/mine", token=seller)[1]["listings"][0]["status"],
                         "active")
        self.assertEqual(self.request("POST", f"/market/{listing}:buy", token=buyer)[0], 200)
        _, mine = self.request("GET", "/market/mine", token=seller)
        self.assertEqual(mine["listings"][0]["status"], "sold")
        self.assertEqual(mine["listings"][0]["seller_id"],
                         self.service.state["users"]["seller"]["island_id"])
        self.assertNotEqual(mine["listings"][0]["seller_id"],
                            self.service.state["users"]["buyer"]["island_id"])
        seller_record = self.service.state["users"]["seller"]
        seller_id = seller_record["island_id"]
        try:
            seller_record["island_id"] = "invalid"
            status, response = self.request("GET", "/market/mine", token=seller)
            self.assertEqual((status, response["error"]), (409, "invalid_listing"))
        finally:
            seller_record["island_id"] = seller_id
        self.assertEqual(self.request("POST", f"/market/{listing}:collect", token=buyer)[0], 403)
        self.assertEqual(self.request("POST", f"/market/{listing}:collect", token=seller)[0], 200)
        self.assertEqual(self.request("POST", f"/market/{listing}:collect", token=seller)[0], 409)
        self.assertEqual(self.request("GET", "/market/mine", token=seller)[1]["total"], 0)
        # 金币在存档里，服务端的模拟 Cash 不参与精灵市场。
        self.assertEqual(self.request("GET", "/cash", token=seller)[1]["balance"], 0)

    def test_market_species_counts_match_all_buyable_listings(self):
        seller, buyer = self.register("count_seller"), self.register("count_buyer")
        listings = []
        for price in (10, 20, 30, 40, 50, 60, 70):
            created = self.request("POST", "/market", {"monster": monster(4), "price": price}, seller)
            listings.append(created[1]["listing"]["id"])
        cancelled = self.request("POST", "/market", {"monster": monster(4), "price": 5}, seller)[1]
        self.request("DELETE", "/market/" + cancelled["listing"]["id"], token=seller)
        self.request("POST", "/market", {"monster": monster(4), "price": 1}, buyer)
        self.request("POST", "/market", {"monster": monster(5), "price": 8}, seller)
        prices = self.request("GET", "/market/prices?attr=1", token=buyer)[1]["prices"]
        self.assertEqual(prices, [{"species": 4, "price": 10, "count": 7},
                                  {"species": 5, "price": 8, "count": 1}])
        self.assertEqual(self.request("GET", "/market?species=4&limit=5", token=buyer)[1]["total"], 7)
        self.assertEqual(self.request("POST", f"/market/{listings[0]}:buy", token=buyer)[0], 200)
        self.assertEqual(self.request("GET", "/market/prices?attr=1", token=buyer)[1]["prices"][0],
                         {"species": 4, "price": 20, "count": 6})

    def test_market_transactions_replay_and_reject_conflicts(self):
        seller, buyer = self.register("txseller"), self.register("txbuyer")
        body = {"monster": monster(7), "price": 25}
        key = "a" * 32
        created = self.request("POST", "/market", body, seller, key)
        self.assertEqual(created[0], 201)
        self.assertEqual(created[1]["transaction_id"], key)
        self.assertEqual(created[1]["service_id"], self.service.state["service_id"])
        identifier = created[1]["result"]["listing"]["id"]
        rejected = self.request("POST", f"/market/{identifier}:buy", {"expected_price": 24},
                                buyer, "1" * 32)
        self.assertEqual(rejected[0], 409)
        self.assertEqual(rejected[1]["result"]["error"], "price_changed")
        self.assertEqual(self.request("POST", f"/market/{identifier}:buy", {"expected_price": 25},
                                      buyer, "b" * 32)[0], 200)
        self.assertEqual(self.request("POST", "/market", body, seller, key), created)
        self.assertEqual(self.request("POST", "/market",
                                      {"monster": monster(7), "price": 26}, seller, key)[0], 409)
        status, transaction = self.request("GET", f"/market/transactions/{key}", token=seller)
        self.assertEqual((status, transaction["status"], transaction["payload"]),
                         (200, 201, created[1]["result"]))
        self.assertEqual(self.request("GET", f"/market/transactions/{key}", token=buyer)[0], 404)
        self.assertEqual(self.request("POST", "/market", body, seller, "bad")[0], 400)
        collect = self.request("POST", f"/market/{identifier}:collect", token=seller,
                               transaction="c" * 32)
        self.assertEqual(self.request("POST", f"/market/{identifier}:collect", token=seller,
                                      transaction="c" * 32), collect)
        rejected = self.request("DELETE", f"/market/{identifier}", token=seller,
                                transaction="d" * 32)
        self.assertEqual(rejected[0], 409)
        self.assertEqual(self.request("DELETE", f"/market/{identifier}", token=seller,
                                      transaction="d" * 32), rejected)

    def test_market_rejects_incomplete_records_without_fabricating_values(self):
        with tempfile.TemporaryDirectory() as directory:
            service = Service(Path(directory))
            _, account = service.request("POST", "/api/v1/auth/register",
                                         {"username": "seller", "password": "safe-test-pass"}, None)
            seller = account["token"]
            _, account = service.request("POST", "/api/v1/auth/register",
                                         {"username": "buyer", "password": "safe-test-pass"}, None)
            buyer = account["token"]
            with self.assertRaises(ServiceError) as invalid:
                service.request("POST", "/api/v1/market", {"monster": {"species": 4}, "price": 25}, seller)
            self.assertEqual(invalid.exception.status, 400)
            legacy = monster(4)
            _, created = service.request("POST", "/api/v1/market", {"monster": legacy, "price": 25}, seller)
            self.assertEqual(service.request("GET", "/api/v1/market", {}, buyer)[1]["listings"][0]["monster"],
                             legacy, "legacy optional fields are not invented")
            service.state["listings"][0]["monster"] = {"species": 4}
            service._persist()
            restarted = Service(Path(directory))
            _, account = restarted.request("POST", "/api/v1/auth/login",
                                           {"username": "buyer", "password": "safe-test-pass"}, None)
            buyer = account["token"]
            _, account = restarted.request("POST", "/api/v1/auth/login",
                                           {"username": "seller", "password": "safe-test-pass"}, None)
            seller = account["token"]
            for path in ("/api/v1/market", "/api/v1/market/prices"):
                with self.assertRaises(ServiceError) as invalid:
                    restarted.request("GET", path, {}, buyer)
                self.assertEqual(invalid.exception.status, 409)
            with self.assertRaises(ServiceError) as invalid:
                restarted.request("GET", "/api/v1/market/mine", {}, seller)
            self.assertEqual(invalid.exception.status, 409)
            with self.assertRaises(ServiceError) as invalid:
                restarted.request("POST", f"/api/v1/market/{created['listing']['id']}:buy", {}, buyer)
            self.assertEqual(invalid.exception.status, 409)
            self.assertEqual(restarted.state["listings"][0]["status"], "active")

    def test_market_transaction_survives_restart_and_rolls_back_failed_persistence(self):
        with tempfile.TemporaryDirectory() as directory:
            service = Service(Path(directory))
            _, account = service.request("POST", "/api/v1/auth/register",
                                         {"username": "restarttx", "password": "safe-test-pass"}, None)
            token = account["token"]
            body = {"monster": monster(8), "price": 30}
            before = json.dumps(service.state, sort_keys=True)
            with patch.object(service, "_persist", side_effect=OSError("write failed")):
                with self.assertRaises(OSError):
                    service.request("POST", "/api/v1/market", body, token, "", "e" * 32,
                                    service.state["service_id"])
            self.assertEqual(json.dumps(service.state, sort_keys=True), before)
            result = service.request("POST", "/api/v1/market", body, token, "", "e" * 32,
                                     service.state["service_id"])
            restarted = Service(Path(directory))
            _, login = restarted.request("POST", "/api/v1/auth/login",
                                         {"username": "restarttx", "password": "safe-test-pass"}, None)
            replay = restarted.request("POST", "/api/v1/market", body, login["token"], "", "e" * 32,
                                       restarted.state["service_id"])
            self.assertEqual(replay, result)
            self.assertEqual(len(restarted.state["listings"]), 1)

    def test_failed_nonmarket_mutations_do_not_leak_into_later_saves(self):
        with tempfile.TemporaryDirectory() as directory:
            service = Service(Path(directory))
            _, account = service.request("POST", "/api/v1/auth/register",
                                         {"username": "rollback", "password": "safe-test-pass"}, None)
            token = account["token"]
            original = json.dumps(service.state, sort_keys=True)
            with self.assertRaises(ServiceError):
                service.request("PUT", "/api/v1/island",
                                {"snapshot": {"level": 3}, "boxes": 1 << 26}, token)
            self.assertEqual(json.dumps(service.state, sort_keys=True), original)
            with patch.object(service, "_persist", side_effect=OSError("write failed")):
                with self.assertRaises(OSError):
                    service.request("PUT", "/api/v1/saves/0", {"save": {"level": 7}}, token)
                with self.assertRaises(OSError):
                    service.request("POST", "/api/v1/auth/register",
                                    {"username": "failed", "password": "safe-test-pass"}, None)
            self.assertEqual(json.dumps(service.state, sort_keys=True), original)
            service.request("PUT", "/api/v1/profile", {"display_name": "ok"}, token)
            restarted = Service(Path(directory))
            self.assertNotIn("failed", restarted.state["users"])
            user = restarted.state["users"]["rollback"]
            self.assertEqual(user["saves"], {})
            self.assertIsNone(user["island"]["snapshot"])

    def test_response_failure_after_persistence_keeps_committed_state(self):
        with tempfile.TemporaryDirectory() as directory:
            service = Service(Path(directory))
            with patch.object(service, "_public_user", side_effect=RuntimeError("response failed")):
                with self.assertRaises(RuntimeError):
                    service.request("POST", "/api/v1/auth/register",
                                    {"username": "committed", "password": "safe-test-pass"}, None)
            restarted = Service(Path(directory))
            self.assertIn("committed", service.state["users"])
            self.assertEqual(service.state["users"], restarted.state["users"])

    def test_market_transaction_refuses_another_service_before_mutating(self):
        token = self.register("wrongservice")
        before = json.dumps(self.service.state, sort_keys=True)
        with self.assertRaisesRegex(ServiceError, "different service"):
            self.service.request("POST", "/api/v1/market",
                                 {"monster": monster(7), "price": 25}, token,
                                 "", "f" * 32, "0" * 32)
        self.assertEqual(json.dumps(self.service.state, sort_keys=True), before)

    def test_service_identity_is_persisted_before_health_reports_it(self):
        with tempfile.TemporaryDirectory() as first, tempfile.TemporaryDirectory() as second:
            service = Service(Path(first))
            _, health = service.request("GET", "/api/v1/health", {}, None)
            self.assertTrue(health["market_transactions"])
            self.assertEqual(health["service_id"],
                             Service(Path(first)).state["service_id"])
            self.assertNotEqual(health["service_id"],
                                Service(Path(second)).state["service_id"])

    def test_island_local_wins_merge_once_with_online_awards(self):
        token = self.register("story_island")
        snapshot = {"level": 1, "experience": [0, 20]}
        body = {"snapshot": snapshot, "standard_points": 10, "local_wins": 2}
        _, first = self.request("PUT", "/island", body, token)
        self.assertEqual(first["standard_points"], 10)
        self.request("POST", "/island/progress", {"island_id": first["id"], "map": 109},
                     token, "f" * 32)
        for count in (3, 3, 2):
            updated = dict(body, local_wins=count, standard_points=5 * count)
            _, synced = self.request("PUT", "/island", updated, token)
            self.assertEqual((synced["standard_points"], synced["local_wins"]), (20, 3))
        self.assertEqual(self.request("PUT", "/island", dict(body, local_wins=-1), token)[0], 400)

    def test_native_island_win_map_boundaries(self):
        owner = self.register("island_bound_owner")
        visitor = self.register("island_bound_guest")
        island_id = self.request("GET", "/island", token=owner)[1]["id"]
        for token, award, name in [(owner, 5, "island_bound_owner"), (visitor, 7, "island_bound_guest")]:
            snapshot = {"level": 1, "experience": [0, 20]}
            self.assertEqual(self.request("PUT", "/island",
                                          {"snapshot": snapshot, "standard_points": 0}, token)[0], 200)
            points = 0
            for map_id in (96, 97, 109, 121, 122):
                key = f"{award * 1000 + map_id:032x}"
                status, receipt = self.request("POST", "/island/progress",
                                               {"island_id": island_id, "map": map_id}, token, key)
                if map_id in (96, 122):
                    self.assertEqual(status, 400)
                else:
                    points += award
                    self.assertEqual(status, 200)
                    self.assertEqual(receipt["result"]["award"], award)
                self.assertEqual(self.service.state["users"][name]["island"]["standard_points"], points)

    def test_island_progress_is_idempotent_and_authoritative(self):
        owner, visitor = self.register("progress_owner"), self.register("progress_visitor")
        owner_id = self.request("GET", "/island", token=owner)[1]["id"]
        visitor_id = self.request("GET", "/island", token=visitor)[1]["id"]
        snapshot = {"level": 1, "experience": [0, 20]}
        self.request("PUT", "/island", {"snapshot": snapshot, "standard_points": 19}, owner)
        self.request("PUT", "/island", {"snapshot": snapshot, "standard_points": 8694}, visitor)
        own_body = {"island_id": owner_id, "map": 97}
        status, own = self.request("POST", "/island/progress", own_body, owner, "a" * 32)
        self.assertEqual(status, 200)
        self.assertEqual((own["result"]["award"], own["result"]["standard_points"]), (5, 24))
        self.assertEqual(self.request("POST", "/island/progress", own_body, owner, "a" * 32)[1], own)
        status, other = self.request("POST", "/island/progress",
                                     {"island_id": owner_id, "map": 121}, visitor, "b" * 32)
        self.assertEqual((status, other["result"]["award"], other["result"]["standard_points"]),
                         (200, 7, 8701))
        self.request("POST", "/island/progress",
                     {"island_id": visitor_id, "map": 97}, visitor, "d" * 32)
        reloaded = Service(self.service.data_dir)
        _, login = reloaded.request("POST", "/auth/login",
                                    {"username": "progress_visitor", "password": "safe-test-pass"}, None)
        status, recovered = reloaded.request("POST", "/island/progress",
                                              {"island_id": owner_id, "map": 121}, login["token"],
                                              "", "b" * 32, reloaded.state["service_id"])
        self.assertEqual((status, recovered["result"]["standard_points"]), (200, 8706))
        self.assertEqual(reloaded.state["users"]["progress_visitor"]["island"]["standard_points"], 8706)
        self.assertEqual(reloaded.state["users"]["progress_owner"]["island"]["standard_points"], 24)
        _, updated = self.request("PUT", "/island",
                                  {"snapshot": snapshot, "standard_points": 0}, visitor)
        self.assertEqual(updated["standard_points"], 8706)
        self.assertEqual(updated["snapshot"]["level"], 30)
        self.assertEqual(updated["snapshot"]["experience"], [6, 600])
        self.assertEqual(self.request("POST", "/island/progress",
                                      {"island_id": visitor_id, "map": 122}, visitor, "c" * 32)[0], 400)
        self.assertEqual(self.request("POST", "/island/progress",
                                      {"island_id": visitor_id, "map": 97}, visitor, "b" * 32)[0], 409)
        capped = self.register("progress_capped")
        capped_id = self.request("GET", "/island", token=capped)[1]["id"]
        self.request("PUT", "/island", {"snapshot": snapshot, "standard_points": 98999}, capped)
        _, maximum = self.request("POST", "/island/progress",
                                  {"island_id": capped_id, "map": 97}, capped, "e" * 32)
        self.assertEqual(maximum["result"]["standard_points"], 99000)
        self.assertEqual(self.request("GET", "/island", token=capped)[1]["snapshot"]["experience"],
                         [1980, 1980])

    def test_island_logs_include_incoming_visitors_and_sort_newest_first(self):
        owner, outgoing, incoming = (
            self.register("history_owner"), self.register("history_outgoing"),
            self.register("history_incoming"))
        owner_id = self.request("GET", "/island", token=owner)[1]["id"]
        outgoing_id = self.request("GET", "/island", token=outgoing)[1]["id"]
        incoming_id = self.request("GET", "/island", token=incoming)[1]["id"]
        snapshot = {"level": 1, "experience": [0, 20]}
        for token in (owner, outgoing, incoming):
            self.request("PUT", "/island", {"snapshot": snapshot}, token)

        with patch("service_island._now", side_effect=[100, 200]):
            self.request("POST", f"/islands/{outgoing_id}/visit", token=owner)
            self.request("POST", f"/islands/{owner_id}/visit", token=incoming)

        logs = self.request("GET", "/island/logs", token=owner)[1]["logs"]
        self.assertEqual([(entry["id"], entry["at"]) for entry in logs],
                         [(incoming_id, 200), (outgoing_id, 100)])

    def test_island_ids_visits_likes_favorites_and_logs_are_scoped_and_persisted(self):
        island_owner, visitor = self.register("islander"), self.register("visitor")
        # 每个账户注册时就有一个 11 位未知岛编号（原生电话号码形态）。
        _, mine = self.request("GET", "/island", token=island_owner)
        island_id = mine["id"]
        self.assertEqual(len(island_id), 11)
        self.assertTrue(island_id.startswith("01") and island_id.isdigit())
        self.assertNotEqual(self.request("GET", "/island", token=visitor)[1]["id"], island_id)
        self.assertEqual(self.request("PUT", "/island", {"snapshot": {"map": "local"}}, island_owner)[0], 200)
        _, listing = self.request("GET", "/islands", token=visitor)
        self.assertIn(island_id, [entry["id"] for entry in listing["islands"]])
        # 读资料不计数：与原生 `Net_unknown_3REQUEST(id, 0, 0)` 只取资料一致。
        _, profile = self.request("GET", f"/islands/{island_id}", token=visitor)
        self.assertEqual(profile["snapshot"], {"map": "local"})
        self.assertFalse(profile["liked"])
        self.assertEqual(self.request("GET", "/island/visits", token=island_owner)[1]["visits"], [])
        # 进入才计数（`Net_unknown_3REQUEST(id, 0, 1)`），两边各自记账。
        status, visited = self.request("POST", f"/islands/{island_id}/visit", token=visitor)
        self.assertEqual(status, 200)
        self.assertEqual(visited["service_id"], self.service.state["service_id"])
        self.assertEqual(self.request("POST", f"/islands/{island_id}/visit",
                                      token=island_owner)[1]["service_id"],
                         self.service.state["service_id"])
        self.assertEqual(visited["island"]["visits"], 1)
        self.assertEqual(self.request("GET", "/island", token=visitor)[1]["my_visits"], 1)
        self.assertEqual(self.request("GET", "/island/visits", token=island_owner)[1]["visits"][0]["username"],
                         "visitor")
        logs = self.request("GET", "/island/logs", token=visitor)[1]["logs"]
        self.assertEqual([logs[0]["id"], logs[0]["username"]], [island_id, "islander"])
        self.assertEqual(self.request("POST", f"/islands/{island_id}/like", token=visitor)[1]["likes"], 1)
        self.assertEqual(self.request("POST", f"/islands/{island_id}/like", token=visitor)[0], 409)
        self.assertEqual(self.request("POST", f"/islands/{island_id}/like", token=island_owner)[0], 400)
        # 按编号加喜欢：重复、自己、格式错、不存在、删除，以及快照里自报的等级进度。
        status, favorites = self.request("POST", "/island/favorites", {"id": island_id}, visitor)
        self.assertEqual(status, 201)
        self.assertEqual([entry["id"] for entry in favorites["favorites"]], [island_id])
        self.assertEqual(self.request("POST", "/island/favorites", {"id": island_id}, visitor)[0], 409)
        own_id = self.request("GET", "/island", token=visitor)[1]["id"]
        self.assertEqual(self.request("POST", "/island/favorites", {"id": own_id}, visitor)[0], 400)
        self.assertEqual(self.request("POST", "/island/favorites", {"id": "12"}, visitor)[0], 400)
        self.assertEqual(self.request("POST", "/island/favorites", {"id": "01999999999"}, visitor)[0], 404)
        self.assertIsNone(self.request("GET", "/island/favorites", token=visitor)[1]["favorites"][0]["level"])
        self.assertEqual(self.request("DELETE", f"/island/favorites/{island_id}", token=visitor)[0], 200)
        self.assertEqual(self.request("GET", "/island/favorites", token=visitor)[1]["favorites"], [])
        self.assertEqual(self.request("PUT", "/island", {"snapshot": {"level": 0}}, island_owner)[0], 400)
        self.assertEqual(self.request("PUT", "/island",
                                     {"snapshot": {"level": 7, "experience": [12, 40]}}, island_owner)[0], 200)
        islands = self.request("GET", "/islands", token=visitor)[1]["islands"]
        self.assertEqual(next(entry["level"] for entry in islands if entry["id"] == island_id), 7)
        # 宝箱位图：岛主上传自己的，访客开箱改的是岛主的（原生 `Map_boxGetData`／包 293）。
        self.assertEqual(self.request("PUT", "/island",
                                     {"snapshot": {"level": 7, "experience": [12, 40]},
                                      "boxes": 1 << 12}, island_owner)[0], 200)
        self.assertEqual(self.request("GET", "/island", token=island_owner)[1]["boxes"], 1 << 12)
        self.assertEqual(self.request("GET", f"/islands/{island_id}", token=visitor)[1]["boxes"], 1 << 12)
        status, taken = self.request("POST", f"/islands/{island_id}/box", {"map": 110}, visitor)
        self.assertEqual(status, 200)
        self.assertEqual(taken["boxes"], (1 << 12) | (1 << 13))
        self.assertEqual(self.request("GET", "/island", token=island_owner)[1]["boxes"],
                         (1 << 12) | (1 << 13))
        self.assertEqual(self.request("POST", f"/islands/{island_id}/box", {"map": 5}, visitor)[0], 400)
        self.assertEqual(self.request("PUT", "/island", {"boxes": 1 << 26}, island_owner)[0], 400)

    def test_island_box_updates_preserve_same_day_and_reject_stale_days(self):
        owner, visitor = self.register("boxowner"), self.register("boxvisitor")
        island_id = self.request("GET", "/island", token=owner)[1]["id"]
        upload = {"snapshot": {"day": 10}, "boxes": 1}
        self.assertEqual(self.request("PUT", "/island", upload, owner)[0], 200)
        self.assertEqual(self.request("POST", f"/islands/{island_id}/box",
                                      {"map": 98, "day": 10}, visitor)[0], 200)
        self.assertEqual(self.request("PUT", "/island", upload, owner)[0], 200)
        self.assertEqual(self.request("GET", "/island", token=owner)[1]["boxes"], 3)
        self.assertEqual(self.request("POST", f"/islands/{island_id}/visit",
                                      token=owner)[1]["boxes"], 3)
        self.assertEqual(self.request("PUT", "/island",
                                      {"snapshot": {"day": 11}, "boxes": 0}, owner)[0], 200)
        self.assertEqual(self.request("GET", "/island", token=owner)[1]["boxes"], 0)
        self.assertEqual(self.request("PUT", "/island", upload, owner)[0], 409)
        self.assertEqual(self.request("POST", f"/islands/{island_id}/box",
                                      {"map": 98, "day": 10}, visitor)[0], 409)
        self.assertEqual(self.request("GET", "/island", token=owner)[1]["boxes"], 0)

    def test_island_box_day_migrates_from_existing_snapshot(self):
        with tempfile.TemporaryDirectory() as directory:
            service = Service(Path(directory))
            _, account = service.request("POST", "/api/v1/auth/register",
                                         {"username": "dayowner", "password": "safe-test-pass"}, None)
            service.request("PUT", "/api/v1/island", {"snapshot": {"day": 7}, "boxes": 3},
                            account["token"])
            del service.state["users"]["dayowner"]["island"]["box_day"]
            service._persist()
            restarted = Service(Path(directory))
            self.assertEqual(restarted.state["users"]["dayowner"]["island"]["box_day"], 7)

    def test_island_box_updates_merge_and_are_replayable(self):
        owner = self.register("claimowner")
        visitors = [self.register("claimvisitorone"), self.register("claimvisitortwo")]
        island_id = self.request("GET", "/island", token=owner)[1]["id"]
        self.assertEqual(self.request("PUT", "/island",
                                      {"snapshot": {"day": 10}, "boxes": 0}, owner)[0], 200)
        path = f"/islands/{island_id}/box-claim"
        body = {"map": 98, "day": 10}
        keys = ["a" * 32, "b" * 32]
        with ThreadPoolExecutor(max_workers=2) as executor:
            results = list(executor.map(
                lambda index: self.request("POST", path, body, visitors[index], keys[index]),
                range(2)))
        self.assertEqual(sorted(status for status, _ in results), [200, 409])
        receipts = {status: data["result"] for status, data in results}
        self.assertEqual(receipts[200]["boxes"], 2)
        self.assertEqual(receipts[409]["error"], "box_already_opened")
        for index in range(2):
            self.assertEqual(self.request("POST", path, body, visitors[index], keys[index]),
                             results[index])
        self.assertEqual(self.request("POST", path, {"map": 99, "day": 10},
                                      visitors[0], keys[0])[0], 409)
        self.assertEqual(self.request("PUT", "/island",
                                      {"snapshot": {"day": 11}, "boxes": 0}, owner)[0], 200)
        self.assertEqual(self.request("POST", path, body, visitors[0], keys[0]), results[0])
        self.assertEqual(self.request("POST", path, body, visitors[1], "c" * 32)[0], 409)
        self.assertEqual(self.request("POST", path, body, visitors[0])[0], 400)

    def test_island_box_claim_survives_restart_and_failed_persistence(self):
        with tempfile.TemporaryDirectory() as directory:
            service = Service(Path(directory))
            _, owner = service.request("POST", "/api/v1/auth/register",
                                       {"username": "restartowner", "password": "safe-test-pass"}, None)
            _, visitor = service.request("POST", "/api/v1/auth/register",
                                         {"username": "restartvisitor", "password": "safe-test-pass"}, None)
            island_id = service.request("GET", "/api/v1/island", None, owner["token"])[1]["id"]
            service.request("PUT", "/api/v1/island", {"snapshot": {"day": 20}, "boxes": 0},
                            owner["token"])
            path = f"/api/v1/islands/{island_id}/box-claim"
            body, key, service_id = {"map": 97, "day": 20}, "d" * 32, service.state["service_id"]
            with self.assertRaises(ServiceError) as wrong_service:
                service.request("POST", path, body, visitor["token"],
                                idempotency_key=key, expected_service_id="e" * 32)
            self.assertEqual(wrong_service.exception.code, "wrong_service")
            with patch.object(service, "_persist", side_effect=OSError("write failed")):
                with self.assertRaises(OSError):
                    service.request("POST", path, body, visitor["token"],
                                    idempotency_key=key, expected_service_id=service_id)
            self.assertEqual(service.request("GET", "/api/v1/island", None, owner["token"])[1]["boxes"], 0)
            claimed = service.request("POST", path, body, visitor["token"],
                                      idempotency_key=key, expected_service_id=service_id)
            restarted = Service(Path(directory))
            _, login = restarted.request("POST", "/api/v1/auth/login",
                                         {"username": "restartvisitor", "password": "safe-test-pass"}, None)
            self.assertEqual(restarted.request("POST", path, body, login["token"],
                                               idempotency_key=key, expected_service_id=service_id), claimed)

    def test_native_cash_credit_does_not_change_saved_gold(self):
        token = self.register("cash-balance")
        save = {"parameter": {"moneyBalance": 100}}
        self.assertEqual(self.request("PUT", "/saves/0", {"save": save}, token)[0], 200)
        for amount, status, balance in [(20, 201, 20), (5, 201, 25), (-3, 400, 25)]:
            with self.subTest(amount=amount):
                self.assertEqual(self.request("POST", "/cash/test-credit", {
                    "amount": amount, "confirm_simulation": True,
                }, token)[0], status)
                self.assertEqual(self.request("GET", "/cash", token=token)[1]["balance"], balance)
                self.assertEqual(self.request("GET", "/saves/0", token=token)[1]["save"]["data"], save)

    def test_rankings_battle_records_and_cash_simulation_safety(self):
        token = self.register("fighter")
        self.assertEqual(self.request("POST", "/battles/records",
                                      {"result": "win", "mode": "ranked"}, token)[0], 201)
        _, records = self.request("GET", "/battles/records", token=token)
        self.assertEqual(records["wins"], 1)
        self.assertEqual(records["rating"], 1000)
        self.assertEqual(records["rank_change"], 0)
        self.assertEqual(records["ranking_basis"], "elo-rating")
        _, ranking = self.request("GET", "/ranking", token=token)
        self.assertEqual(ranking["own"], next(entry for entry in ranking["entries"]
                                             if entry["username"] == "fighter"))
        self.assertRegex(ranking["own"]["id"], r"^\d{11}$")
        fighter_rank = next(index + 1 for index, entry in enumerate(ranking["entries"])
                            if entry["username"] == "fighter")
        self.assertEqual(records["rank"], fighter_rank)
        self.assertEqual(self.request("POST", "/cash/purchase",
                                      {"amount": 5}, token)[0], 501)
        self.assertEqual(self.request("POST", "/cash/test-credit",
                                      {"amount": 50}, token)[0], 400)
        _, credit = self.request("POST", "/cash/test-credit", {
            "amount": 50, "confirm_simulation": True,
        }, token)
        self.assertTrue(credit["simulated"])
        self.assertEqual(self.request("GET", "/cash", token=token)[1]["balance"], 50)

    def test_battle_ranking_prioritizes_rating_over_win_record(self):
        lower_rating = self.register("rating-low")
        self.register("rating-high")
        self.service.state["users"]["rating-low"]["battle"].update({"rating": 900, "wins": 50})
        self.service.state["users"]["rating-high"]["battle"].update({"rating": 1100, "wins": 0})

        _, ranking = self.request("GET", "/ranking", token=lower_rating)
        names = [entry["username"] for entry in ranking["entries"]]
        self.assertLess(names.index("rating-high"), names.index("rating-low"))

    def test_elo_rating_delta_uses_signed_win_loss_and_draw_scores(self):
        delta = Service._elo_rating_delta
        self.assertEqual(delta(1000, 1000, "win"), 16)
        self.assertEqual(delta(1000, 1000, "loss"), -16)
        self.assertEqual(delta(1000, 1000, "draw"), 0)
        self.assertEqual(delta(800, 1200, "win"), 29)
        user = {"battle": {"rating": 3, "rank_change": 0}}
        opponent = {"battle": {"rating": 0, "rank_change": 0}}
        self.assertEqual(Service._update_battle_ratings(user, opponent, "loss"), (-3, 3))
        self.assertEqual((user["battle"]["rating"], opponent["battle"]["rating"]), (0, 3))

    def test_legacy_accounts_receive_default_battle_rating_fields(self):
        with tempfile.TemporaryDirectory() as directory:
            service = Service(Path(directory))
            service.request("POST", "/api/v1/auth/register",
                            {"username": "rating-legacy", "password": "safe-test-pass"}, None)
            battle = service.state["users"]["rating-legacy"]["battle"]
            battle.pop("rating")
            battle.pop("rank_change")
            service._persist()

            restored = Service(Path(directory))
            restored_battle = restored.state["users"]["rating-legacy"]["battle"]
            self.assertEqual((restored_battle["rating"], restored_battle["rank_change"]),
                             (1000, 0))

    def test_battle_team_registration_and_lookup(self):
        alice = self.register("team-alice")
        bob = self.register("team-bob")
        self.assertEqual(self.request("GET", "/battles/teams/team-alice", token=bob)[0], 404)
        team = [monster(1), monster(2)]
        team[0]["passiveSlots"] = [{"id": 3, "level": 1}]
        self.assertEqual(self.request("PUT", "/battles/team", {"team": team}, alice)[0], 200)
        details = self.request("GET", "/battles/teams/team-alice", token=bob)[1]
        self.assertEqual(details["team"], team)
        self.assertEqual(details["opponent"]["team"], team)
        self.assertEqual(details["opponent"]["id"],
                         self.request("GET", "/island", token=alice)[1]["id"])
        self.assertEqual(details["own"]["username"], "team-bob")
        self.assertEqual(details["own"]["team"], [])
        self.assertGreater(details["opponent"]["rank"], 0)
        self.assertEqual(self.request("PUT", "/battles/team", {"team": team * 2}, alice)[0], 400)
        self.assertEqual(self.request("PUT", "/battles/team", {"team": [monster(1, 0)]}, alice)[0], 400)
        restarted = Service(Path(self.temporary.name))
        token = restarted.request("POST", "/auth/login",
                                  {"username": "team-bob", "password": "safe-test-pass"}, None)[1]["token"]
        self.assertEqual(restarted.request("GET", "/battles/teams/team-alice", {}, token)[1]["team"], team)
        self.assertEqual(self.request("GET", "/battles/teams/team-alice")[0], 401)

    def test_battle_mode_counts_survive_log_truncation_and_legacy_migration(self):
        complete = {"battle": {"wins": 0, "losses": 0, "draws": 0, "log": [], "rating": 1000}}
        for _ in range(101):
            Service._record_battle(complete, "win", "ranked")
        Service._record_battle(complete, "win", "challenge")
        Service._record_battle(complete, "win", "rematch")
        Service._record_battle(complete, "loss", "friendly")
        self.assertEqual(len(complete["battle"]["log"]), 100)
        counts = Service._battle_mode_counts(complete["battle"])
        self.assertEqual(counts["ranked"]["wins"], 103)
        self.assertEqual(counts["friendly"]["losses"], 1)
        legacy = {"battle": {"wins": 101, "losses": 0, "draws": 0, "rating": 1000,
                             "log": [{"mode": "ranked", "result": "win"}] * 100}}
        Service._record_battle(legacy, "win", "ranked")
        self.assertIsNone(Service._battle_mode_counts(legacy["battle"]))

    def test_battle_opponents_filter_unregistered_teams_and_friends(self):
        alice = self.register("opponents-alice")
        bob = self.register("opponents-bob")
        self.register("opponents-empty")
        self.assertEqual(self.request("PUT", "/battles/team", {"team": [monster(1)]}, alice)[0], 200)
        self.assertEqual(self.request("PUT", "/battles/team", {"team": [monster(2)]}, bob)[0], 200)
        bob_id = self.service.state["users"]["opponents-bob"]["island_id"]
        status, added = self.request("POST", "/friends", {"username": bob_id}, alice)
        self.assertEqual(status, 201)
        self.assertEqual((added["friend"], added["id"], added["friends"]),
                         ("opponents-bob", bob_id, ["opponents-bob"]))
        status, response = self.request("GET", "/battles/opponents?mode=friendly", token=alice)
        self.assertEqual(status, 200)
        self.assertEqual([entry["username"] for entry in response["entries"]], ["opponents-bob"])
        self.assertEqual((response["entries"][0]["rating"], response["entries"][0]["id"]),
                         (self.service.state["users"]["opponents-bob"]["battle"]["rating"],
                          self.service.state["users"]["opponents-bob"]["island_id"]))
        status, response = self.request("GET", "/battles/opponents?mode=challenge", token=alice)
        self.assertEqual(status, 200)
        names = [entry["username"] for entry in response["entries"]]
        self.assertIn("opponents-bob", names)
        self.assertNotIn("opponents-alice", names)
        self.assertNotIn("opponents-empty", names)
        self.assertEqual(self.request("GET", "/battles/opponents?mode=invalid", token=alice)[0], 400)

    def test_battle_opponents_use_native_rank_windows(self):
        with tempfile.TemporaryDirectory() as directory:
            service = Service(Path(directory))
            for index in range(110):
                name = f"window-{index:02}"
                service.state["users"][name] = {
                    "username": name, "profile": {"display_name": name}, "friends": [],
                    "island_id": f"010{index + 1:04d}0001",
                    "battle": {"rating": 1000, "wins": 110 - index, "losses": 0, "team": [monster(1)]}}
            # N030/N031. The server removes self after choosing the native window.
            for mode in ("quick", "ranked", "challenge"):
                cases = [(1, 1), (5, 1), (6, 1), (7, 2), (32, 27), (100, 95)]
                size = 10
                if mode == "challenge":
                    cases = [(1, 1), (30, 1), (31, 1), (32, 2), (80, 50)]
                    size = 35
                for own, start in cases:
                    with self.subTest(mode=mode, own=own):
                        token = service._issue_token(f"window-{own - 1:02}")
                        status, payload = service.request("GET", "/api/v1/battles/opponents",
                                                          {}, token, "mode=" + mode)
                        self.assertEqual(status, 200)
                        self.assertEqual([entry["rank"] for entry in payload["entries"]],
                                         [rank for rank in range(start, start + size) if rank != own])

    def test_battle_encounter_snapshot_and_idempotent_result(self):
        alice = self.register("encounter-alice")
        bob = self.register("encounter-bob")
        other = self.register("encounter-other")
        self.assertEqual(self.request("PUT", "/battles/team", {"team": [monster(1)]}, alice)[0], 200)
        self.assertEqual(self.request("PUT", "/battles/team", {"team": [monster(2)]}, bob)[0], 200)
        path = "/battles/encounters/" + "a" * 32
        key = "a" * 32
        request = {"username": "encounter-alice", "mode": "ranked", "opponent": "encounter-bob"}
        self.assertEqual(self.request("PUT", path, request, alice)[0], 409)
        self.assertEqual(self.request("PUT", path, request, alice, "c" * 32)[0], 409)
        self.assertEqual(self.request("PUT", path, dict(request, username="encounter-other"),
                                      alice, key)[0], 409)
        status, first = self.request("PUT", path, request, alice, key)
        self.assertEqual(status, 201)
        self.assertEqual(first["service_id"], self.service.state["service_id"])
        self.assertEqual(first["username"], "encounter-alice")
        self.assertEqual(first["encounter"]["team"], [monster(2)])
        self.assertEqual(first["encounter"]["own_team"], [monster(1)])
        self.assertEqual(self.request("PUT", "/battles/team", {"team": [monster(4)]}, alice)[0], 200)
        self.assertEqual(self.request("PUT", "/battles/team", {"team": [monster(3)]}, bob)[0], 200)
        self.assertEqual(self.request("PUT", path, request, alice, key)[1], first)
        rematch_path = "/battles/encounters/" + "b" * 32
        self.assertEqual(self.request("PUT", rematch_path,
                                      {"username": "encounter-alice", "mode": "rematch",
                                       "opponent": "encounter-bob"}, alice, "b" * 32)[0], 201)
        self.assertEqual(self.request("GET", path, token=other, transaction=key)[0], 404)
        self.assertEqual(self.request("POST", path, {"username": "encounter-other", "result": "win"},
                                      alice, key)[0], 409)
        before = self.request("GET", "/ranking", token=alice)[1]["entries"]
        ranks_before = {entry["username"]: entry["rank"] for entry in before}
        self.assertEqual(self.request("POST", path, {"username": "encounter-alice", "result": "win"}, alice, key)[0], 200)
        self.assertEqual(self.request("POST", path, {"username": "encounter-alice", "result": "win"}, alice, key)[0], 200)
        self.assertEqual(self.request("POST", path, {"username": "encounter-alice", "result": "loss"}, alice, key)[0], 409)
        records = self.request("GET", "/battles/records", token=alice)[1]
        self.assertEqual(records["wins"], 1)
        self.assertEqual((records["rating"], records["rank_change"]), (1016, 16))
        self.assertEqual(records["log"][0]["opponent"], "encounter-bob")
        self.assertEqual(records["log"][0]["id"], self.service.state["users"]["encounter-bob"]["island_id"])
        self.assertEqual(records["log"][0]["rank"], ranks_before["encounter-bob"])
        self.assertEqual(records["log"][0]["rank_change"], 16)
        passive = self.request("GET", "/battles/records", token=bob)[1]
        self.assertEqual((passive["losses"], passive["rating"], passive["rank_change"]),
                         (1, 984, -16))
        self.assertEqual(passive["log"][0]["result"], "loss")
        self.assertEqual(passive["log"][0]["opponent"], "encounter-alice")
        self.assertEqual(passive["log"][0]["rank"], ranks_before["encounter-alice"])
        self.assertEqual(passive["log"][0]["rank_change"], -16)
        ranking = self.request("GET", "/ranking", token=alice)[1]["entries"]
        self.assertLess(
            next(index for index, entry in enumerate(ranking) if entry["username"] == "encounter-alice"),
            next(index for index, entry in enumerate(ranking) if entry["username"] == "encounter-bob"))
        restarted = Service(Path(self.temporary.name))
        token = restarted.request("POST", "/auth/login",
                                  {"username": "encounter-alice", "password": "safe-test-pass"}, None)[1]["token"]
        with self.assertRaises(ServiceError):
            restarted.request("POST", path, {"username": "encounter-alice", "result": "win"}, token,
                              idempotency_key=key, expected_service_id="d" * 32)
        self.assertEqual(restarted.request("POST", path, {"username": "encounter-alice", "result": "win"}, token,
                                           idempotency_key=key,
                                           expected_service_id=restarted.state["service_id"])[0], 200)
        self.assertEqual(restarted.request("GET", "/battles/records", {}, token)[1]["wins"], 1)
        restarted_bob = restarted.request(
            "POST", "/auth/login",
            {"username": "encounter-bob", "password": "safe-test-pass"}, None)[1]["token"]
        self.assertEqual(restarted.request("GET", "/battles/records", {}, restarted_bob)[1]["losses"], 1)

    def test_friends_and_match_records(self):
        alice, bob = self.register("alice-battle"), self.register("bob-battle")
        status, friends = self.request("POST", "/friends", {"username": "bob-battle"}, alice)
        self.assertEqual(status, 201)
        self.assertEqual(friends["friends"], ["bob-battle"])
        self.assertEqual(self.request("POST", "/friends",
                                      {"username": "bob-battle"}, alice)[0], 409)
        status, created = self.request("POST", "/battles/matches", {
            "mode": "friendly", "opponent": "bob-battle",
        }, alice)
        self.assertEqual(status, 201)
        match_id = created["match"]["id"]
        self.assertTrue(created["simulation"])
        self.assertEqual(self.request("POST", f"/battles/matches/{match_id}",
                                      {"result": "win"}, alice)[0], 200)
        self.assertEqual(self.request("POST", f"/battles/matches/{match_id}",
                                      {"result": "loss"}, bob)[0], 200)
        self.assertEqual(self.request("GET", f"/battles/matches/{match_id}", token=bob)[1]
                         ["match"]["status"], "complete")

    def test_invalid_json_and_large_payload_are_rejected(self):
        connection = http.client.HTTPConnection("127.0.0.1", self.port, timeout=3)
        connection.request("POST", "/api/v1/auth/register", b"{bad",
                           {"Content-Length": "4", "Content-Type": "application/json"})
        response = connection.getresponse()
        self.assertEqual(response.status, 400)
        response.read()
        connection.close()
        self.assertEqual(self.request("POST", "/auth/register",
                                      {"username": "bad/name", "password": "safe-test-pass"})[0], 400)


if __name__ == "__main__":
    unittest.main()
