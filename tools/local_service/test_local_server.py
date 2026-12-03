import http.client
import json
import tempfile
import threading
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from unittest.mock import patch
from local_server import LocalService, LocalServiceServer, ServiceError


def monster(species, level=5):
    return {"species": species, "level": level, "nativeArguments": [species, level, 0, -1, 0]}


class LocalServiceTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temporary = tempfile.TemporaryDirectory()
        cls.service = LocalService(Path(cls.temporary.name))
        cls.server = LocalServiceServer(("127.0.0.1", 0), cls.service)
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

    def test_cors_lets_the_web_export_preflight_and_call_the_service(self):
        connection = http.client.HTTPConnection("127.0.0.1", self.port, timeout=3)
        connection.request("OPTIONS", "/api/v1/health", headers={
            "Origin": "http://127.0.0.1:8060",
            "Access-Control-Request-Method": "GET",
            "Access-Control-Request-Headers": "content-type",
        })
        response = connection.getresponse()
        self.assertEqual(response.status, 204)
        self.assertEqual(response.getheader("Access-Control-Allow-Origin"), "*")
        self.assertIn("GET", response.getheader("Access-Control-Allow-Methods"))
        response.read()
        connection.close()
        connection = http.client.HTTPConnection("127.0.0.1", self.port, timeout=3)
        connection.request("GET", "/api/v1/health",
                           headers={"Origin": "http://127.0.0.1:8060"})
        response = connection.getresponse()
        self.assertEqual(response.status, 200)
        self.assertEqual(response.getheader("Access-Control-Allow-Origin"), "*")
        response.read()
        connection.close()

    def test_health_and_capabilities_are_explicit_about_disabled_real_services(self):
        self.assertEqual(self.request("GET", "/health")[0], 200)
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

    def test_save_slots_validate_range_and_survive_service_restart(self):
        token = self.register("saver")
        self.assertEqual(self.request("PUT", "/saves/2", {"save": {}}, token)[0], 400)
        self.assertEqual(self.request("PUT", "/saves/0", {"save": {"version": 1}}, token)[0], 200)
        replacement = LocalService(Path(self.temporary.name))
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
        # 属性／种族筛选与每种族最低价（原生 auction_list2 每种族一条价格）。
        self.assertEqual(self.request("GET", "/market?attr=1", token=buyer)[1]["total"], 1)
        self.assertEqual(self.request("GET", "/market?attr=2", token=buyer)[1]["total"], 0)
        self.assertEqual(self.request("GET", "/market?species=4", token=buyer)[1]["total"], 1)
        prices = self.request("GET", "/market/prices?attr=1", token=buyer)[1]["prices"]
        self.assertEqual(prices, [{"species": 4, "price": 25}])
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
        self.assertEqual(self.request("POST", f"/market/{listing}:collect", token=buyer)[0], 403)
        self.assertEqual(self.request("POST", f"/market/{listing}:collect", token=seller)[0], 200)
        self.assertEqual(self.request("POST", f"/market/{listing}:collect", token=seller)[0], 409)
        self.assertEqual(self.request("GET", "/market/mine", token=seller)[1]["total"], 0)
        # 金币在存档里，服务端的模拟 Cash 不参与精灵市场。
        self.assertEqual(self.request("GET", "/cash", token=seller)[1]["balance"], 0)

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
            service = LocalService(Path(directory))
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
            restarted = LocalService(Path(directory))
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
            service = LocalService(Path(directory))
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
            restarted = LocalService(Path(directory))
            _, login = restarted.request("POST", "/api/v1/auth/login",
                                         {"username": "restarttx", "password": "safe-test-pass"}, None)
            replay = restarted.request("POST", "/api/v1/market", body, login["token"], "", "e" * 32,
                                       restarted.state["service_id"])
            self.assertEqual(replay, result)
            self.assertEqual(len(restarted.state["listings"]), 1)

    def test_failed_nonmarket_mutations_do_not_leak_into_later_saves(self):
        with tempfile.TemporaryDirectory() as directory:
            service = LocalService(Path(directory))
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
            restarted = LocalService(Path(directory))
            self.assertNotIn("failed", restarted.state["users"])
            user = restarted.state["users"]["rollback"]
            self.assertEqual(user["saves"], {})
            self.assertIsNone(user["island"]["snapshot"])

    def test_response_failure_after_persistence_keeps_committed_state(self):
        with tempfile.TemporaryDirectory() as directory:
            service = LocalService(Path(directory))
            with patch.object(service, "_public_user", side_effect=RuntimeError("response failed")):
                with self.assertRaises(RuntimeError):
                    service.request("POST", "/api/v1/auth/register",
                                    {"username": "committed", "password": "safe-test-pass"}, None)
            restarted = LocalService(Path(directory))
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
            service = LocalService(Path(first))
            _, health = service.request("GET", "/api/v1/health", {}, None)
            self.assertTrue(health["market_transactions"])
            self.assertEqual(health["service_id"],
                             LocalService(Path(first)).state["service_id"])
            self.assertNotEqual(health["service_id"],
                                LocalService(Path(second)).state["service_id"])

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
            service = LocalService(Path(directory))
            _, account = service.request("POST", "/api/v1/auth/register",
                                         {"username": "dayowner", "password": "safe-test-pass"}, None)
            service.request("PUT", "/api/v1/island", {"snapshot": {"day": 7}, "boxes": 3},
                            account["token"])
            del service.state["users"]["dayowner"]["island"]["box_day"]
            service._persist()
            restarted = LocalService(Path(directory))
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
        self.assertEqual([status for status, _ in results], [200, 200])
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
            service = LocalService(Path(directory))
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
            restarted = LocalService(Path(directory))
            _, login = restarted.request("POST", "/api/v1/auth/login",
                                         {"username": "restartvisitor", "password": "safe-test-pass"}, None)
            self.assertEqual(restarted.request("POST", path, body, login["token"],
                                               idempotency_key=key, expected_service_id=service_id), claimed)

    def test_rankings_battle_records_and_cash_simulation_safety(self):
        token = self.register("fighter")
        self.assertEqual(self.request("POST", "/battles/records",
                                      {"result": "win", "mode": "ranked"}, token)[0], 201)
        _, records = self.request("GET", "/battles/records", token=token)
        self.assertEqual(records["wins"], 1)
        self.assertEqual(records["ranking_basis"], "local-recorded-wins-losses")
        _, ranking = self.request("GET", "/ranking", token=token)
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

    def test_local_friends_and_match_records(self):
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
