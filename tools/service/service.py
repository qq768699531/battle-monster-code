"""Core account storage and compatibility-service request dispatch."""

from __future__ import annotations

import copy
import hashlib
import hmac
import json
import os
import re
import secrets
import threading
from collections.abc import Callable
from pathlib import Path
from typing import Any
from urllib.parse import parse_qs, unquote, urlsplit
from service_common import (
    API_PREFIX, ISLAND_DEFAULTS, ISLAND_LOCAL_WINS_MAX, ISLAND_PROGRESS_MAX, MAX_BATTLE_RATING, MAX_PASSWORD,
    PBKDF2_ROUNDS, ServiceError, _now, _object, _valid_island_id, _valid_name,
)
from service_battle import BattleRoutes
from service_cash import CashRoutes
from service_cloud import CloudRoutes
from service_island import IslandRoutes
from service_mail import MailRoutes
from service_market import MarketRoutes

class ServiceCore:
    """Persistent account-scoped data and explicit simulation capabilities."""

    def __init__(self, data_dir: Path, shared: bool = False):
        self.data_dir = data_dir
        self.shared = shared
        self.data_dir.mkdir(parents=True, exist_ok=True)
        self.path = self.data_dir / "service.json"
        self.lock = threading.RLock()
        self.tokens: dict[str, str] = {}
        self._persist_count = 0
        self.state = self._load()
        if "service_id" not in self.state:
            self.state["service_id"] = secrets.token_hex(16)
            self._persist()
        elif not isinstance(self.state["service_id"], str) or \
                not re.fullmatch(r"[0-9a-f]{32}", self.state["service_id"]):
            raise RuntimeError("Service data has an invalid service identifier.")

    def _load(self) -> dict[str, Any]:
        if not self.path.exists():
            return {"version": 1, "users": {}, "listings": [], "matches": []}
        try:
            data = json.loads(self.path.read_text(encoding="utf-8"))
        except (OSError, UnicodeError, json.JSONDecodeError) as error:
            raise RuntimeError(f"Cannot load service data: {error}") from error
        if not isinstance(data, dict) or data.get("version") != 1 or \
                not isinstance(data.get("users"), dict) or \
                not isinstance(data.get("listings"), list) or \
                not isinstance(data.get("matches"), list):
            raise RuntimeError("Service data has an unsupported or invalid structure.")
        for namespace in ("market_transactions", "island_box_transactions", "island_progress_transactions", "mail_transactions"):
            transactions = data.setdefault(namespace, {})
            if not isinstance(transactions, dict) or any(
                    not isinstance(owner, str) or not isinstance(records, dict) or any(
                        not isinstance(key, str) or not re.fullmatch(r"[0-9a-f]{32}", key) or
                        not isinstance(record, dict) or
                        not isinstance(record.get("fingerprint"), str) or
                        not re.fullmatch(r"[0-9a-f]{64}", record["fingerprint"]) or
                        type(record.get("status")) is not int or
                        not isinstance(record.get("payload"), dict)
                        for key, record in records.items())
                    for owner, records in transactions.items()):
                raise RuntimeError(f"Service data has invalid {namespace}.")
        # 旧数据文件里的未知岛只有 snapshot／likes／visits／visited／liked_by，
        # 新字段（my_visits／favorites／log）在这里补默认值；读到时补齐，不必升版本号。
        for user in data["users"].values():
            if not isinstance(user, dict):
                raise RuntimeError("Service data has an invalid user record.")
            battle = user.setdefault("battle", {})
            if not isinstance(battle, dict):
                raise RuntimeError("Service data has an invalid battle record.")
            battle.setdefault("rating", 1000)
            battle.setdefault("rank_change", 0)
            if type(battle["rating"]) is not int or \
                    not 0 <= battle["rating"] <= MAX_BATTLE_RATING or \
                    type(battle["rank_change"]) is not int or \
                    not -MAX_BATTLE_RATING <= battle["rank_change"] <= MAX_BATTLE_RATING:
                raise RuntimeError("Service data has an invalid battle rating.")
            island = user.setdefault("island", {})
            if not isinstance(island, dict):
                raise RuntimeError("Service data has an invalid island record.")
            if "box_day" not in island:
                snapshot = island.get("snapshot")
                day = None
                if isinstance(snapshot, dict):
                    day = snapshot.get("day")
                island["box_day"] = None
                if type(day) is int and day >= 0:
                    island["box_day"] = day
            for key, default in ISLAND_DEFAULTS.items():
                island.setdefault(key, copy.deepcopy(default))
            if island["box_day"] is not None and \
                    (type(island["box_day"]) is not int or island["box_day"] < 0):
                raise RuntimeError("Service data has an invalid island box day.")
            if island["standard_points"] is not None and \
                    (type(island["standard_points"]) is not int or
                     not 0 <= island["standard_points"] <= ISLAND_PROGRESS_MAX):
                raise RuntimeError("Service data has invalid island progress.")
            if type(island["local_wins"]) is not int or not 0 <= island["local_wins"] <= ISLAND_LOCAL_WINS_MAX:
                raise RuntimeError("Service data has invalid island local wins.")
        # 旧数据的账户没有公开编号：按注册同一条路径补一个，并去重。
        seen: set[str] = set()
        for user in data["users"].values():
            if user.get("save_id_account"):
                if not _valid_island_id(user.get("island_id")) or \
                        user.get("username") != user["island_id"]:
                    raise RuntimeError("Service data has an invalid save ID account.")
                continue
            current = user.get("island_id")
            if _valid_island_id(current) and current not in seen:
                seen.add(current)
                continue
            user["island_id"] = self._new_island_id(seen)
            seen.add(user["island_id"])
        return data

    def _persist(self) -> None:
        temporary = self.path.with_suffix(".pending")
        encoded = json.dumps(self.state, ensure_ascii=False, separators=(",", ":"))
        with temporary.open("w", encoding="utf-8", newline="\n") as stream:
            stream.write(encoded)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, self.path)
        self._persist_count += 1

    @staticmethod
    def _password_record(password: str, salt: bytes | None = None) -> dict[str, str]:
        salt = salt or secrets.token_bytes(16)
        digest = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, PBKDF2_ROUNDS)
        return {"salt": salt.hex(), "digest": digest.hex()}

    @staticmethod
    def _password_matches(password: str, record: Any) -> bool:
        if not isinstance(record, dict):
            return False
        try:
            salt = bytes.fromhex(record["salt"])
            expected = bytes.fromhex(record["digest"])
        except (KeyError, ValueError) as error:
            raise RuntimeError("Stored password record is invalid.") from error
        actual = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, PBKDF2_ROUNDS)
        return hmac.compare_digest(actual, expected)

    @staticmethod
    def _replace_username(value: str, username: str, replacement: str) -> str:
        if value == username:
            return replacement
        return value

    @staticmethod
    def _relocate_island_history(island: dict[str, Any], username: str, replacement: str) -> None:
        for key in ("visited", "log"):
            for record in island[key]:
                if record.get("username") == username:
                    record["username"] = replacement

    def _relocate_legacy_username(self, username: str) -> None:
        # 旧用户名与存档 ID 共用索引；迁走旧记录及其引用，避免新存档继承旧数据。
        users = self.state["users"]
        while True:
            replacement = "legacy_" + secrets.token_hex(8)
            if replacement.casefold() not in {name.casefold() for name in users}:
                break
        legacy = users.pop(username)
        legacy["username"] = replacement
        users[replacement] = legacy
        for token, owner in self.tokens.items():
            if owner == username:
                self.tokens[token] = replacement
        for namespace in ("market_transactions", "island_box_transactions", "island_progress_transactions", "mail_transactions"):
            records = self.state.get(namespace, {})
            if username in records:
                records[replacement] = records.pop(username)
        for listing in self.state["listings"]:
            for key in ("seller", "buyer"):
                if listing.get(key) == username:
                    listing[key] = replacement
        for match in self.state["matches"]:
            match["players"] = [self._replace_username(player, username, replacement)
                                for player in match["players"]]
            if username in match["results"]:
                match["results"][replacement] = match["results"].pop(username)
        for user in users.values():
            user["friends"] = [self._replace_username(friend, username, replacement)
                               for friend in user["friends"]]
            for message in user["mail"]:
                if message.get("from") == username:
                    message["from"] = replacement
            battle = user["battle"]
            for record in battle["log"]:
                if record.get("opponent") == username:
                    record["opponent"] = replacement
            for encounter in battle.get("encounters", {}).values():
                if encounter.get("opponent") == username:
                    encounter["opponent"] = replacement
            island = user["island"]
            island["liked_by"] = [self._replace_username(name, username, replacement)
                                   for name in island["liked_by"]]
            self._relocate_island_history(island, username, replacement)

    def _new_user(self, username: str, password: str | None, island_id: Any = None,
                  save_id: bool = False) -> dict[str, Any]:
        if not _valid_name(username):
            raise ServiceError(400, "invalid_username", "Use 1-24 letters, numbers, '_' or '-'.")
        if not save_id and (not isinstance(password, str) or not 8 <= len(password) <= MAX_PASSWORD):
            raise ServiceError(400, "invalid_password", "Password must contain 8-128 characters.")
        if username.casefold() in {key.casefold() for key in self.state["users"]}:
            raise ServiceError(409, "name_taken", "This username is already registered.")
        if island_id is not None:
            if not _valid_island_id(island_id):
                raise ServiceError(400, "invalid_island_id", "Invalid save identifier.")
            if not save_id and self._find_by_island_id(island_id) is not None:
                raise ServiceError(409, "island_id_taken", "This save identifier is already registered.")
        else:
            island_id = self._new_island_id()
        password_record = None
        if not save_id:
            password_record = self._password_record(password)
        user = {
            "username": username,
            "island_id": island_id,
            "password": password_record,
            "save_id_account": save_id,
            "created_at": _now(),
            "profile": {"display_name": username, "bio": ""},
            "saves": {},
            "mail": [],
            "mailbox": [],
            "friends": [],
            "battle": {"rating": 1000, "rank_change": 0,
                       "wins": 0, "losses": 0, "draws": 0, "log": [],
                       "mode_counts": self._empty_battle_mode_counts()},
            "island": copy.deepcopy(ISLAND_DEFAULTS),
            "cash": {"balance": 0, "ledger": []},
        }
        self.state["users"][username] = user
        self._persist()
        return user

    def _new_island_id(self, taken: set[str] | None = None) -> str:
        """分配一个未被占用的 11 位未知岛编号（原生电话号码形态，`Online_phnIsERROR` 可校验）。"""
        used = taken
        if taken is None:
            used = {str(user.get("island_id", "")) for user in self.state["users"].values()}
        while True:
            candidate = "01" + str(secrets.randbelow(10)) + \
                str(secrets.randbelow(9000) + 1000) + str(secrets.randbelow(9000) + 1000)
            if candidate not in used:
                return candidate

    def _issue_token(self, username: str) -> str:
        token = secrets.token_urlsafe(32)
        self.tokens[token] = username
        return token

    def authenticate(self, token: str | None) -> str:
        if not token:
            raise ServiceError(401, "unauthorized", "Sign in to a account first.")
        username = self.tokens.get(token)
        if username is None or username not in self.state["users"]:
            raise ServiceError(401, "unauthorized", "The session is no longer valid.")
        return username

    def _user(self, username: str) -> dict[str, Any]:
        return self.state["users"][username]

    def _transactional_mutation(self, username: str, method: str, route: str,
                                body: dict[str, Any], key: str | None,
                                expected_service_id: str | None, namespace: str,
                                apply: Callable[[], tuple[int, dict[str, Any]]]
                                ) -> tuple[int, dict[str, Any]]:
        if key is not None and not re.fullmatch(r"[0-9a-f]{32}", key):
            raise ServiceError(400, "invalid_transaction", "Invalid market transaction identifier.")
        if key is not None and expected_service_id != self.state["service_id"]:
            raise ServiceError(409, "wrong_service", "Transaction belongs to a different service.")
        try:
            serialized = json.dumps([method, route, body], sort_keys=True, ensure_ascii=False,
                                    separators=(",", ":"), allow_nan=False)
        except (ValueError, TypeError) as error:
            raise ServiceError(400, "invalid_input", "Market request must be valid JSON.") from error
        fingerprint = hashlib.sha256(serialized.encode("utf-8")).hexdigest()
        transactions = self.state.get(namespace, {}).get(username, {})
        existing = None
        if key is not None:
            existing = transactions.get(key)
        if existing is not None:
            if existing["fingerprint"] != fingerprint:
                raise ServiceError(409, "transaction_conflict", "Transaction request differs.")
            return existing["status"], self._transaction_receipt(key, existing["payload"])

        before = copy.deepcopy(self.state)
        try:
            try:
                status, payload = apply()
            except ServiceError as error:
                if key is None:
                    raise
                status, payload = error.status, {"error": error.code, "message": str(error)}
            if key is not None:
                records = self.state.setdefault(namespace, {}).setdefault(username, {})
                records[key] = {"fingerprint": fingerprint, "status": status,
                                "payload": copy.deepcopy(payload)}
            self._persist()
        except Exception:
            self.state = before
            raise
        if key is not None:
            return status, self._transaction_receipt(key, payload)
        return status, payload

    def _transaction_receipt(self, key: str, payload: dict[str, Any]) -> dict[str, Any]:
        return {"transaction_id": key, "service_id": self.state["service_id"],
                "result": copy.deepcopy(payload)}

    def request(self, method: str, path: str, body: Any, token: str | None,
                query: str = "", idempotency_key: str | None = None,
                expected_service_id: str | None = None) -> tuple[int, dict[str, Any]]:
        with self.lock:
            before = None
            if method in ("POST", "PUT", "DELETE", "PATCH"):
                before = copy.deepcopy(self.state)
            tokens = self.tokens.copy()
            persisted = self._persist_count
            try:
                return self._request(method, path, body, token, query, idempotency_key,
                                     expected_service_id)
            except Exception:
                # Once persisted, the on-disk state is authoritative even if response construction fails.
                if before is not None and self._persist_count == persisted:
                    self.state = before
                    self.tokens = tokens
                raise

    @staticmethod
    def _slot(value: str) -> int:
        try:
            slot = int(value)
        except ValueError as error:
            raise ServiceError(400, "invalid_slot", "Slot must be 0 or 1.") from error
        if slot not in [0, 1]:
            raise ServiceError(400, "invalid_slot", "Slot must be 0 or 1.")
        return slot

    @staticmethod
    def _public_user(user: dict[str, Any]) -> dict[str, Any]:
        return {"username": user["username"], "profile": user["profile"],
                "island_id": user["island_id"]}

    def _replace_legacy_with_save_id(self, island_id: str) -> dict[str, Any]:
        previous_state = copy.deepcopy(self.state)
        previous_tokens = self.tokens.copy()
        created = False
        try:
            self._relocate_legacy_username(island_id)
            user = self._new_user(island_id, None, island_id, save_id=True)
            created = True
        finally:
            if not created:
                self.state = previous_state
                self.tokens = previous_tokens
        return user

    def _request_public(
            self, method: str, route: str, body: dict[str, Any], token: str | None
            ) -> tuple[int, dict[str, Any]] | None:
        if route == "/health" and method == "GET":
            return 200, {"ok": True, "service": "battlemonster-local", "version": 1,
                         "service_id": self.state["service_id"],
                         "market_transactions": True, "island_box_transactions": True,
                         "island_progress_transactions": True,
                         "mail_transactions": True, "mail_paid_gifts": True,
                         "battle_encounters": True}

        if route == "/time" and method == "GET":
            return 200, {"server_time": _now()}

        if route == "/capabilities" and method == "GET":
            return 200, {
                "authentication": "save-id",
                "sms": "disabled",
                "payment": "simulated-only",
                "features": ["profile", "saves", "mail", "battle-records",
                             "battle-lobbies", "friends", "ranking", "market",
                             "island", "cash-simulation"],
            }

        if route == "/auth/save-id" and method == "POST":
            island_id = body.get("island_id")
            if not _valid_island_id(island_id):
                raise ServiceError(400, "invalid_island_id", "Invalid save identifier.")
            user = self.state["users"].get(island_id)
            if user is not None and not user.get("save_id_account"):
                user = self._replace_legacy_with_save_id(island_id)
            if user is None:
                user = self._new_user(island_id, None, island_id, save_id=True)
            elif not user.get("save_id_account") or user.get("island_id") != island_id:
                raise ServiceError(409, "island_id_taken", "This identifier belongs to a legacy account.")
            return 200, {"token": self._issue_token(island_id), "user": self._public_user(user)}

        if route == "/auth/register" and method == "POST":
            user = self._new_user(body.get("username"), body.get("password"), body.get("island_id"))
            session = self._issue_token(user["username"])
            return 201, {"token": session, "user": self._public_user(user)}

        if route == "/auth/login" and method == "POST":
            username, password = body.get("username"), body.get("password")
            if not isinstance(username, str) or not isinstance(password, str):
                raise ServiceError(400, "invalid_input", "username and password are required.")
            user = next((value for key, value in self.state["users"].items()
                         if key.casefold() == username.casefold()), None)
            if user is None or not self._password_matches(password, user["password"]):
                raise ServiceError(401, "invalid_credentials", "Username or password is incorrect.")
            return 200, {"token": self._issue_token(user["username"]),
                         "user": self._public_user(user)}
        return None

    def _request_account(
            self, method: str, route: str, body: dict[str, Any], username: str,
            user: dict[str, Any], parts: list[str]
            ) -> tuple[int, dict[str, Any]] | None:
        if route == "/auth/logout" and method == "POST":
            self.tokens.pop(token or "", None)
            return 200, {"ok": True}

        if route == "/profile" and method == "GET":
            return 200, {"profile": user["profile"], "username": username}

        if route == "/profile" and method == "PUT":
            display = body.get("display_name", username)
            bio = body.get("bio", "")
            if not isinstance(display, str) or not 1 <= len(display) <= 32 or \
                    not isinstance(bio, str) or len(bio) > 160:
                raise ServiceError(400, "invalid_input", "Invalid profile fields.")
            user["profile"] = {"display_name": display, "bio": bio}
            self._persist()
            return 200, {"profile": user["profile"]}

        if route == "/saves" and method == "GET":
            return 200, {"slots": sorted(int(slot) for slot in user["saves"])}

        if len(parts) == 2 and parts[0] == "saves":
            slot = self._slot(parts[1])
            if method == "GET":
                if str(slot) not in user["saves"]:
                    raise ServiceError(404, "save_missing", "No uploaded save exists in this slot.")
                return 200, {"slot": slot, "save": user["saves"][str(slot)]}
            if method == "PUT":
                save = body.get("save")
                if not isinstance(save, dict) or len(json.dumps(save)) > 512_000:
                    raise ServiceError(400, "invalid_save", "Save must be an object under 512 KB.")
                user["saves"][str(slot)] = {"updated_at": _now(), "data": save}
                self._persist()
                return 200, {"slot": slot, "saved": True}
            if method == "DELETE":
                removed = user["saves"].pop(str(slot), None) is not None
                self._persist()
                return 200, {"slot": slot, "deleted": removed}
        return None

    def _request(self, method: str, path: str, body: Any, token: str | None,
                 query: str = "", idempotency_key: str | None = None,
                 expected_service_id: str | None = None) -> tuple[int, dict[str, Any]]:
        if body is None:
            body = {}
        else:
            body = _object(body)
        route = path.removeprefix(API_PREFIX).rstrip("/") or "/"
        params = parse_qs(query)
        parts = route.strip("/").split("/")
        with self.lock:
            if self.shared and method == "POST" and (
                    route == "/cash/test-credit" or route == "/battles/records" or
                    route == "/battles/matches" or route.startswith("/battles/matches/")):
                raise ServiceError(403, "shared_endpoint_disabled",
                                   "This simulation endpoint is disabled on a shared service.")
            if method == "POST" and route in ("/cloud/upload", "/cloud/claim", "/cloud/finish"):
                return self._cloud_save(parts[1], body)
            response = self._request_public(method, route, body, token)
            if response is not None:
                return response
            username = self.authenticate(token)
            user = self._user(username)
            response = self._request_account(method, route, body, username, user, parts)
            if response is not None:
                return response
            for handler in (self._request_mail, self._request_battle, self._request_market,
                            self._request_island, self._request_cash):
                response = handler(method, route, body, username, user, params, parts,
                                   idempotency_key, expected_service_id)
                if response is not None:
                    return response
        raise ServiceError(404, "not_found", "Route not found.")

class Service(MailRoutes, BattleRoutes, MarketRoutes, IslandRoutes, CashRoutes, CloudRoutes, ServiceCore):
    pass
