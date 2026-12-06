#!/usr/bin/env python3
"""Loopback backend for local use or an HTTPS reverse-proxied shared service."""

from __future__ import annotations

import argparse
import copy
import hashlib
import hmac
import json
import os
import re
import secrets
import threading
import time
from collections.abc import Callable
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any
from urllib.parse import parse_qs, unquote, urlsplit


MAX_BODY = 1_048_576
MAX_NAME = 24
MAX_PASSWORD = 128
PBKDF2_ROUNDS = 180_000
API_PREFIX = "/api/v1"
MAX_BATTLE_RATING = 2_147_483_647
BATTLE_RATING_K_FACTOR = 32
BATTLE_RATING_SCALE = 400.0
BATTLE_MODE_GROUPS = {
    "quick": "ranked", "ranked": "ranked", "challenge": "ranked", "rematch": "ranked",
    "friendly": "friendly", "local": "offline", "offline": "offline",
}
BATTLE_RANKED_MODES = frozenset(
    mode for mode, group in BATTLE_MODE_GROUPS.items() if group == "ranked")
# 喜欢列表上限：原生消息 314「喜欢列表的上限是10人」。
MAX_ISLAND_FAVORITES = 10
# 访问记录上限（收到／发出各留 100 条，和原生日志环形缓冲同量级）。
MAX_ISLAND_LOG = 100
# 未知岛快照里客户端自报的等级进度上限（`Param_stdSET` 的 level 上限同主角等级 99）。
ISLAND_LEVEL_MAX = 99
ISLAND_PROGRESS_MAX = 99000
# 未知岛账户级字段；旧数据文件缺的键在 `_load` 里按这份默认值补齐。
ISLAND_DEFAULTS = {"snapshot": None, "likes": 0, "visits": 0, "my_visits": 0,
                   "visited": [], "liked_by": [], "favorites": [], "log": [],
                   "box_taken": 0, "box_day": None, "standard_points": None}
# 未知岛公开编号：11 位数字，按原生电话号码的格式（`Online_phnIsERROR` 的判据）：
# "01" 开头、第 3..6 位与第 6..10 位两组四位数字都不是 0。
ISLAND_ID_LENGTH = 11
# 岛群地图号范围：m97..m121，宝箱位图就是这 25 张图。
ISLAND_MAP_FIRST = 97
ISLAND_MAP_LAST = 121
# 原版 Battle_Drop_FRIEND 的 26 组 (道具号, 数量)；26 组由年内日数与账户随机码取模。
DAILY_MAIL_GIFTS = (
    (1003, 10), (1004, 10), (1006, 5), (1007, 5), (1017, 5), (1019, 2),
    (1020, 2), (1021, 2), (1022, 2), (1023, 2), (1024, 2), (7000, 2),
    (7001, 2), (7004, 2), (7005, 2), (7006, 2), (7007, 2), (7009, 1),
    (7010, 1), (7013, 1), (7014, 1), (7019, 2), (7020, 2),
    (26000, 1000), (26000, 2000), (26000, 3000),
)


class ServiceError(Exception):
    def __init__(self, status: int, code: str, message: str):
        super().__init__(message)
        self.status = status
        self.code = code


def _now() -> int:
    return int(time.time())


def _valid_name(value: Any) -> bool:
    return isinstance(value, str) and 1 <= len(value) <= MAX_NAME and \
        all(char.isalnum() or char in "_-" for char in value)


def _positive_int(value: Any, label: str, maximum: int = 2_000_000_000) -> int:
    if isinstance(value, bool) or not isinstance(value, int) or value <= 0 or value > maximum:
        raise ServiceError(400, "invalid_input", f"{label} must be a positive integer.")
    return value


def _valid_island_id(value: Any) -> bool:
    """未知岛编号：11 位数字、`01` 开头、两组四位数字都不是 0（原生 `Online_phnIsERROR`）。"""
    if not isinstance(value, str) or len(value) != ISLAND_ID_LENGTH or \
            not value.isascii() or not value.isdigit():
        return False
    return value.startswith("01") and int(value[3:7]) > 0 and int(value[7:11]) > 0


def _object(value: Any, label: str = "request") -> dict[str, Any]:
    if not isinstance(value, dict):
        raise ServiceError(400, "invalid_input", f"{label} must be an object.")
    return value


# 原生每个属性 22 个种族格（`Book.MONSTER_SLOTS`）；种类页只列前 17 格，但筛选按 22 分组。
MARKET_GROUP_SIZE = 22


def _query_int(params: dict[str, list[str]], key: str, fallback: int) -> int:
    values = params.get(key)
    if not values:
        return fallback
    try:
        return int(values[0])
    except (TypeError, ValueError):
        return fallback


def _valid_monster(monster: Any) -> bool:
    if not isinstance(monster, dict):
        return False
    for key, maximum in (("species", 65535), ("level", 99)):
        if type(monster.get(key)) is not int or not 0 <= monster[key] <= maximum:
            return False
    args = monster.get("nativeArguments")
    if not isinstance(args, list) or len(args) != 5 or any(
            type(value) is not int or abs(value) > 9007199254740991 for value in args):
        return False
    for key, maximum in (("nickname", 6), ("hp", 65535), ("sp", 127),
                         ("brainCurrent", 255), ("brainLimit", 255),
                         ("experience", 2147483647)):
        if key in monster and (type(monster[key]) is not int or not 0 <= monster[key] <= maximum):
            return False
    return True


def _valid_mail_gift(gift: Any) -> bool:
    if not isinstance(gift, dict):
        return False
    kind = gift.get("kind")
    if kind == "money":
        return set(gift) == {"kind", "amount"} and type(gift["amount"]) is int and \
            0 < gift["amount"] <= 2_000_000_000
    if kind == "monster":
        return set(gift) == {"kind", "monster"} and _valid_monster(gift["monster"]) and \
            gift["monster"]["level"] > 0
    if kind == "item":
        return set(gift) == {"kind", "id", "quantity"} and type(gift["id"]) is int and \
            0 <= gift["id"] < 23000 and type(gift["quantity"]) is int and \
            0 < gift["quantity"] <= 65535
    return False


def _require_market_listing(listing: Any) -> None:
    if not isinstance(listing, dict) or not isinstance(listing.get("id"), str) or \
            not re.fullmatch(r"[0-9a-f]{16}", listing["id"]) or \
            not _valid_name(listing.get("seller")) or \
            type(listing.get("price")) is not int or not 0 < listing["price"] <= 1_000_000 or \
            listing.get("status") not in ("active", "sold", "cancelled") or \
            (listing["status"] == "sold" and not _valid_name(listing.get("buyer"))) or \
            ("collected" in listing and type(listing["collected"]) is not bool) or \
            not _valid_monster(listing.get("monster")):
        raise ServiceError(409, "invalid_listing", "Stored market listing is invalid.")


class LocalService:
    """Persistent account-scoped data and explicit local simulation capabilities."""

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
            raise RuntimeError("Local service data has an invalid service identifier.")

    def _load(self) -> dict[str, Any]:
        if not self.path.exists():
            return {"version": 1, "users": {}, "listings": [], "matches": []}
        try:
            data = json.loads(self.path.read_text(encoding="utf-8"))
        except (OSError, UnicodeError, json.JSONDecodeError) as error:
            raise RuntimeError(f"Cannot load local service data: {error}") from error
        if not isinstance(data, dict) or data.get("version") != 1 or \
                not isinstance(data.get("users"), dict) or \
                not isinstance(data.get("listings"), list) or \
                not isinstance(data.get("matches"), list):
            raise RuntimeError("Local service data has an unsupported or invalid structure.")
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
                raise RuntimeError(f"Local service data has invalid {namespace}.")
        # 旧数据文件里的未知岛只有 snapshot／likes／visits／visited／liked_by，
        # 新字段（my_visits／favorites／log）在这里补默认值；读到时补齐，不必升版本号。
        for user in data["users"].values():
            if not isinstance(user, dict):
                raise RuntimeError("Local service data has an invalid user record.")
            battle = user.setdefault("battle", {})
            if not isinstance(battle, dict):
                raise RuntimeError("Local service data has an invalid battle record.")
            battle.setdefault("rating", 1000)
            battle.setdefault("rank_change", 0)
            if type(battle["rating"]) is not int or \
                    not 0 <= battle["rating"] <= MAX_BATTLE_RATING or \
                    type(battle["rank_change"]) is not int or \
                    not -MAX_BATTLE_RATING <= battle["rank_change"] <= MAX_BATTLE_RATING:
                raise RuntimeError("Local service data has an invalid battle rating.")
            island = user.setdefault("island", {})
            if not isinstance(island, dict):
                raise RuntimeError("Local service data has an invalid island record.")
            if "box_day" not in island:
                snapshot = island.get("snapshot")
                day = snapshot.get("day") if isinstance(snapshot, dict) else None
                island["box_day"] = day if type(day) is int and day >= 0 else None
            for key, default in ISLAND_DEFAULTS.items():
                island.setdefault(key, copy.deepcopy(default))
            if island["box_day"] is not None and \
                    (type(island["box_day"]) is not int or island["box_day"] < 0):
                raise RuntimeError("Local service data has an invalid island box day.")
            if island["standard_points"] is not None and \
                    (type(island["standard_points"]) is not int or
                     not 0 <= island["standard_points"] <= ISLAND_PROGRESS_MAX):
                raise RuntimeError("Local service data has invalid island progress.")
        # 旧数据的账户没有公开编号：按注册同一条路径补一个，并去重。
        seen: set[str] = set()
        for user in data["users"].values():
            if user.get("save_id_account"):
                if not _valid_island_id(user.get("island_id")) or \
                        user.get("username") != user["island_id"]:
                    raise RuntimeError("Local service data has an invalid save ID account.")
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
        except (KeyError, ValueError):
            return False
        actual = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, PBKDF2_ROUNDS)
        return hmac.compare_digest(actual, expected)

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
            match["players"] = [replacement if player == username else player
                                for player in match["players"]]
            if username in match["results"]:
                match["results"][replacement] = match["results"].pop(username)
        for user in users.values():
            user["friends"] = [replacement if friend == username else friend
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
            island["liked_by"] = [replacement if name == username else name
                                   for name in island["liked_by"]]
            for key in ("visited", "log"):
                for record in island[key]:
                    if record.get("username") == username:
                        record["username"] = replacement

    def _new_user(self, username: str, password: str | None, island_id: Any = None,
                  save_id: bool = False) -> dict[str, Any]:
        if not _valid_name(username):
            raise ServiceError(400, "invalid_username", "Use 1-24 letters, numbers, '_' or '-'.")
        if not save_id and (not isinstance(password, str) or not 8 <= len(password) <= MAX_PASSWORD):
            raise ServiceError(400, "invalid_password", "Password must contain 8-128 characters.")
        if username.casefold() in {key.casefold() for key in self.state["users"]}:
            raise ServiceError(409, "name_taken", "This local username is already registered.")
        if island_id is not None:
            if not _valid_island_id(island_id):
                raise ServiceError(400, "invalid_island_id", "Invalid save identifier.")
            if not save_id and self._find_by_island_id(island_id) is not None:
                raise ServiceError(409, "island_id_taken", "This save identifier is already registered.")
        else:
            island_id = self._new_island_id()
        user = {
            "username": username,
            "island_id": island_id,
            "password": None if save_id else self._password_record(password),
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
        used = taken if taken is not None else {
            str(user.get("island_id", "")) for user in self.state["users"].values()}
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
            raise ServiceError(401, "unauthorized", "Sign in to a local account first.")
        username = self.tokens.get(token)
        if username is None or username not in self.state["users"]:
            raise ServiceError(401, "unauthorized", "The local session is no longer valid.")
        return username

    def _user(self, username: str) -> dict[str, Any]:
        return self.state["users"][username]

    ## 精灵市场的四种查询（原生 `Net_auction_2/3 REQUEST` 的服务端替身）：按属性／种类筛选、
    ## 按排序码排序、按页取。排序码与原生一致：0／1 价格序两个方向、3／4 等级序两个方向，
    ## 其它值保持上架顺序（原生客户端默认发 2）。
    def _market_rows(self, viewer: str, params: dict[str, list[str]]) -> list[dict[str, Any]]:
        rows = []
        for item in self.state["listings"]:
            if not isinstance(item, dict) or item.get("status") not in ("active", "sold", "cancelled") \
                    or not _valid_name(item.get("seller")):
                raise ServiceError(409, "invalid_listing", "Stored market listing is invalid.")
            if item["status"] == "active" and item["seller"] != viewer:
                _require_market_listing(item)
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
            listings.append({**item, "seller_id": seller["island_id"]})
        return {"total": len(rows), "page": page, "limit": limit,
                "listings": listings}

    ## 每种族统计购买者可见的在售数量；保留最低价字段供已有客户端使用。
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

    ## 自己的出售列表：在售与已售未收款的都算（原生出售列表两种状态并存）。
    def _market_mine(self, username: str, params: dict[str, list[str]]) -> dict[str, Any]:
        rows = []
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
                listings.append(item)
        return {"total": len(rows), "page": page, "limit": limit,
                "listings": listings}

    def _market_mutation(self, username: str, method: str, route: str,
                         body: dict[str, Any], key: str | None,
                         expected_service_id: str | None) -> tuple[int, dict[str, Any]]:
        return self._transactional_mutation(
            username, method, route, body, key, expected_service_id, "market_transactions",
            lambda: self._apply_market_mutation(username, method, route, body, key is not None))

    def _mail_mutation(self, username: str, route: str, body: dict[str, Any],
                       key: str | None, expected_service_id: str | None,
                       apply: Callable[[], tuple[int, dict[str, Any]]]) -> tuple[int, dict[str, Any]]:
        if key is None:
            raise ServiceError(400, "invalid_transaction", "A mail transaction identifier is required.")
        return self._transactional_mutation(username, "POST", route, body, key,
                                            expected_service_id, "mail_transactions", apply)

    @staticmethod
    def _daily_mail_gift(user: dict[str, Any]) -> dict[str, Any]:
        # 兼容服务以账户编号稳定派生随机码，服务端本地时间加 12 小时后换日。
        now = time.localtime(_now() + 12 * 60 * 60)
        day = f"{now.tm_year:04d}-{now.tm_yday:03d}"
        random_code = int.from_bytes(hashlib.sha256(user["island_id"].encode()).digest()[:4], "big") % 100
        item_id, quantity = DAILY_MAIL_GIFTS[(now.tm_yday - 1 + random_code) % len(DAILY_MAIL_GIFTS)]
        gift = {"kind": "money", "amount": quantity} if item_id == 26000 else \
            {"kind": "item", "id": item_id, "quantity": quantity}
        return {"day": day, "gift": gift, "available": user.get("mail_gift_day") != day}

    def _send_mail(self, username: str, body: dict[str, Any]) -> tuple[int, dict[str, Any]]:
        recipient_id = body.get("recipient_id")
        gift = body.get("gift")
        if set(body) not in ({"recipient_id", "gift"}, {"recipient_id", "gift", "present_day"},
                             {"recipient_id", "gift", "price"}) or \
                not _valid_island_id(recipient_id) or \
                not _valid_mail_gift(gift):
            raise ServiceError(400, "invalid_mail", "Invalid recipient or gift.")
        price = body.get("price", 0)
        if type(price) is not int or not 0 <= price <= 20000 or \
                (price and gift["kind"] != "monster"):
            raise ServiceError(400, "invalid_mail", "Invalid requested payment.")
        if "present_day" in body:
            daily = self._daily_mail_gift(self._user(username))
            if not daily["available"]:
                raise ServiceError(409, "present_used", "Today's gift has already been sent.")
            if body["present_day"] != daily["day"] or gift != daily["gift"]:
                raise ServiceError(409, "present_changed", "Today's gift has changed.")
        target = self._find_by_island_id(recipient_id)
        if target is None:
            raise ServiceError(404, "recipient_missing", "Recipient not found.")
        if target["username"] == username:
            raise ServiceError(400, "invalid_mail", "You cannot send a gift to yourself.")
        message = {"id": secrets.token_hex(8), "from": self._user(username)["island_id"],
                   "gift": copy.deepcopy(gift), "created_at": _now()}
        if price:
            message["price"] = price
        mailbox = target.setdefault("mailbox", [])
        if not isinstance(mailbox, list):
            raise ServiceError(409, "invalid_mailbox", "Recipient mailbox is invalid.")
        mailbox.append(message)
        if "present_day" in body:
            self._user(username)["mail_gift_day"] = body["present_day"]
        return 201, {"message": message, "recipient_id": recipient_id}

    def _claim_mail(self, username: str, mail_id: str, body: dict[str, Any]) -> tuple[int, dict[str, Any]]:
        if not re.fullmatch(r"[0-9a-f]{16}", mail_id) or set(body) not in ({"gift"}, {"gift", "price"}) or \
                not _valid_mail_gift(body["gift"]):
            raise ServiceError(400, "invalid_mail", "Invalid mail claim.")
        mailbox = self._user(username).setdefault("mailbox", [])
        if not isinstance(mailbox, list):
            raise ServiceError(409, "invalid_mailbox", "Mailbox is invalid.")
        for index, message in enumerate(mailbox):
            if not isinstance(message, dict) or not _valid_mail_gift(message.get("gift")):
                raise ServiceError(409, "invalid_mailbox", "Mailbox contains an invalid message.")
            if message.get("id") == mail_id:
                price = message.get("price", 0)
                if type(price) is not int or not 0 <= price <= 20000 or \
                        (price and message["gift"]["kind"] != "monster"):
                    raise ServiceError(409, "invalid_mailbox", "Mail payment is invalid.")
                if message["gift"] != body["gift"] or body.get("price", 0) != price or \
                        type(body.get("price", 0)) is not int:
                    raise ServiceError(409, "mail_changed", "Mail gift does not match the request.")
                if price:
                    sender = self._find_by_island_id(message.get("from"))
                    if sender is None or not isinstance(sender.get("mailbox", []), list):
                        raise ServiceError(409, "recipient_missing", "Payment recipient is unavailable.")
                    sender.setdefault("mailbox", []).append({
                        "id": secrets.token_hex(8), "from": self._user(username)["island_id"],
                        "gift": {"kind": "money", "amount": price}, "created_at": _now()})
                return 200, {"message": mailbox.pop(index)}
        raise ServiceError(404, "mail_missing", "Message not found.")

    def _delete_mail(self, username: str, mail_id: str, body: dict[str, Any]) -> tuple[int, dict[str, Any]]:
        if not re.fullmatch(r"[0-9a-f]{16}", mail_id) or body:
            raise ServiceError(400, "invalid_mail", "Invalid mail deletion.")
        mailbox = self._user(username).setdefault("mailbox", [])
        if not isinstance(mailbox, list):
            raise ServiceError(409, "invalid_mailbox", "Mailbox is invalid.")
        for index, message in enumerate(mailbox):
            if not isinstance(message, dict):
                raise ServiceError(409, "invalid_mailbox", "Mailbox contains an invalid message.")
            if message.get("id") == mail_id:
                mailbox.pop(index)
                return 200, {"id": mail_id, "deleted": True}
        raise ServiceError(404, "mail_missing", "Message not found.")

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
        existing = transactions.get(key) if key is not None else None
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
        return status, self._transaction_receipt(key, payload) if key is not None else payload

    def _transaction_receipt(self, key: str, payload: dict[str, Any]) -> dict[str, Any]:
        return {"transaction_id": key, "service_id": self.state["service_id"],
                "result": copy.deepcopy(payload)}

    def _claim_island_box(self, raw_id: str, body: dict[str, Any]) -> tuple[int, dict[str, Any]]:
        island_id, target = self._island_target(raw_id)
        island = self._island(target)
        map_id, day = body.get("map"), body.get("day")
        if type(map_id) is not int or not ISLAND_MAP_FIRST <= map_id <= ISLAND_MAP_LAST:
            raise ServiceError(400, "invalid_island_map", "map must be an island map number (97-121).")
        if type(day) is not int or day < 0:
            raise ServiceError(400, "invalid_island_day", "day must be a nonnegative integer.")
        if day != island["box_day"]:
            raise ServiceError(409, "stale_island_day", "Island day changed before the box claim.")
        bit = 1 << (map_id - ISLAND_MAP_FIRST)
        island["box_taken"] = int(island["box_taken"]) | bit
        return 200, {"island_id": island_id, "map": map_id, "day": day,
                     "boxes": island["box_taken"]}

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
        listing_id = part.rsplit(":", 1)[0] if buying or collecting else part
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
        else:
            if listing["seller"] == username:
                raise ServiceError(400, "self_purchase", "You cannot buy your own listing.")
            if listing["status"] != "active":
                raise ServiceError(409, "listing_closed", "This listing is no longer active.")
            if transactional and (type(body.get("expected_price")) is not int or
                                  body["expected_price"] != listing["price"]):
                raise ServiceError(409, "price_changed", "Market listing price does not match.")
            listing["status"] = "sold"
            listing["buyer"] = username
            listing["sold_at"] = _now()
        return 200, {"listing": listing}

    def request(self, method: str, path: str, body: Any, token: str | None,
                query: str = "", idempotency_key: str | None = None,
                expected_service_id: str | None = None) -> tuple[int, dict[str, Any]]:
        with self.lock:
            before = copy.deepcopy(self.state) if method in ("POST", "PUT", "DELETE", "PATCH") else None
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

    def _request(self, method: str, path: str, body: Any, token: str | None,
                 query: str = "", idempotency_key: str | None = None,
                 expected_service_id: str | None = None) -> tuple[int, dict[str, Any]]:
        body = _object(body) if body is not None else {}
        route = path.removeprefix(API_PREFIX).rstrip("/") or "/"
        params = parse_qs(query)
        with self.lock:
            if self.shared and method == "POST" and (
                    route == "/cash/test-credit" or route == "/battles/records" or
                    route == "/battles/matches" or route.startswith("/battles/matches/")):
                raise ServiceError(403, "shared_endpoint_disabled",
                                   "This simulation endpoint is disabled on a shared service.")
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

            username = self.authenticate(token)
            user = self._user(username)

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
            parts = route.strip("/").split("/")
            if route == "/mailbox/present" and method == "GET":
                return 200, self._daily_mail_gift(user)
            if route == "/mailbox" and method == "GET":
                mailbox = user.get("mailbox", [])
                if not isinstance(mailbox, list) or any(
                        not isinstance(entry, dict) or
                        not isinstance(entry.get("id"), str) or
                        not re.fullmatch(r"[0-9a-f]{16}", entry["id"]) or
                        not _valid_island_id(entry.get("from")) or
                        type(entry.get("created_at")) is not int or entry["created_at"] <= 0 or
                        not _valid_mail_gift(entry.get("gift")) or
                        type(entry.get("price", 0)) is not int or
                        not 0 <= entry.get("price", 0) <= 20000 or
                        (entry.get("price", 0) > 0 and entry["gift"]["kind"] != "monster")
                        for entry in mailbox):
                    raise ServiceError(409, "invalid_mailbox", "Mailbox contains an invalid message.")
                return 200, {"messages": copy.deepcopy(mailbox),
                             "quarantined": len(user["mail"])}
            if route == "/mailbox" and method == "POST":
                return self._mail_mutation(username, route, body, idempotency_key,
                                           expected_service_id, lambda: self._send_mail(username, body))
            if len(parts) == 3 and parts[0] == "mailbox" and parts[2] == "claim" and method == "POST":
                return self._mail_mutation(username, route, body, idempotency_key,
                                           expected_service_id,
                                           lambda: self._claim_mail(username, parts[1], body))
            if len(parts) == 3 and parts[0] == "mailbox" and parts[2] == "delete" and method == "POST":
                return self._mail_mutation(username, route, body, idempotency_key,
                                           expected_service_id,
                                           lambda: self._delete_mail(username, parts[1], body))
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

            if route == "/mail" and method == "GET":
                return 200, {"messages": user["mail"]}
            if route == "/mail" and method == "POST":
                recipient = body.get("recipient")
                message = body.get("message", "")
                if not isinstance(recipient, str) or recipient not in self.state["users"] or \
                        not isinstance(message, str) or len(message) > 240:
                    raise ServiceError(400, "invalid_mail", "A local recipient and message (max 240 chars) are required.")
                if recipient == username:
                    raise ServiceError(400, "invalid_mail", "You cannot send a gift to yourself.")
                mail = {"id": secrets.token_hex(8), "from": username, "message": message,
                        "created_at": _now(), "claimed": False, "gift": body.get("gift")}
                if mail["gift"] is not None and not isinstance(mail["gift"], dict):
                    raise ServiceError(400, "invalid_mail", "gift must be an object.")
                self._user(recipient)["mail"].append(mail)
                self._persist()
                return 201, {"message": mail}
            if len(parts) == 2 and parts[0] == "mail" and method == "POST":
                message = next((entry for entry in user["mail"] if entry["id"] == parts[1]), None)
                if message is None:
                    raise ServiceError(404, "mail_missing", "Message not found.")
                message["claimed"] = True
                self._persist()
                return 200, {"message": message}

            if route == "/battles/records" and method == "GET":
                ranking = self._battle_ranking()
                rank = next(index + 1 for index, entry in enumerate(ranking)
                            if entry["username"] == username)
                return 200, {"username": username, "rating": user["battle"]["rating"], "wins": user["battle"]["wins"],
                             "losses": user["battle"]["losses"], "draws": user["battle"]["draws"],
                             "rank": rank, "rank_change": user["battle"]["rank_change"],
                             "log": user["battle"]["log"],
                             "mode_counts": self._battle_mode_counts(user["battle"]),
                             "ranking_basis": "elo-rating"}
            if route == "/battles/opponents" and method == "GET":
                mode = params.get("mode", [""])[0]
                if mode not in ("quick", "ranked", "friendly", "challenge"):
                    raise ServiceError(400, "invalid_mode", "Unsupported battle mode.")
                ranking = self._battle_ranking()
                own_rank = next(index + 1 for index, entry in enumerate(ranking)
                                if entry["username"] == username)
                indexed = list(enumerate(ranking, start=1))
                if mode in ("quick", "ranked"):
                    start = max(1, own_rank - 5)
                    indexed = indexed[start - 1:start - 1 + 10]
                elif mode == "challenge":
                    start = max(1, own_rank - 30)
                    indexed = indexed[start - 1:start - 1 + 35]
                else:
                    indexed = [(rank, entry) for rank, entry in indexed
                               if entry["username"] in user["friends"]]
                return 200, {"entries": [
                    {"username": entry["username"], "display_name": entry["profile"]["display_name"],
                     "rank": rank, "wins": entry["battle"]["wins"],
                     "losses": entry["battle"]["losses"], "rating": entry["battle"]["rating"],
                     "id": entry["island_id"]}
                    for rank, entry in indexed if entry["username"] != username and
                    isinstance(entry["battle"].get("team"), list) and entry["battle"]["team"]]}
            if route == "/battles/team" and method == "PUT":
                # Online_Basic_List_mKeyPressed submits the three party slots before
                # opening the battle zone. This is a local save-record substitute,
                # not the original packed wire format.
                team = body.get("team")
                if not isinstance(team, list) or len(team) > 3 or any(
                        not _valid_monster(member) or member["level"] == 0 for member in team):
                    raise ServiceError(400, "invalid_battle_team", "Invalid battle team.")
                user["battle"]["team"] = copy.deepcopy(team)
                self._persist()
                return 200, {"registered": True}
            if len(parts) == 3 and parts[:2] == ["battles", "teams"] and method == "GET":
                owner = self.state["users"].get(unquote(parts[2]))
                if owner is None or "team" not in owner["battle"]:
                    raise ServiceError(404, "battle_team_missing", "Battle team not registered.")
                ranking = self._battle_ranking()
                def summary(entry: dict[str, Any]) -> dict[str, Any]:
                    return {"username": entry["username"],
                            "display_name": entry["profile"]["display_name"],
                            "rank": next(index + 1 for index, ranked in enumerate(ranking)
                                         if ranked["username"] == entry["username"]),
                            "wins": entry["battle"]["wins"], "losses": entry["battle"]["losses"],
                            "id": entry["island_id"],
                            "team": copy.deepcopy(entry["battle"].get("team", []))}
                return 200, {"username": owner["username"],
                             "team": copy.deepcopy(owner["battle"]["team"]),
                             "opponent": summary(owner), "own": summary(user)}
            if len(parts) == 3 and parts[:2] == ["battles", "encounters"]:
                encounter_id = parts[2]
                if not re.fullmatch(r"[0-9a-f]{32}", encounter_id):
                    raise ServiceError(400, "invalid_encounter", "Invalid encounter identifier.")
                if idempotency_key != encounter_id or expected_service_id != self.state["service_id"]:
                    raise ServiceError(409, "encounter_identity_mismatch",
                                       "Encounter identifier or local service does not match.")
                if method in ("PUT", "POST") and body.get("username") != username:
                    raise ServiceError(409, "encounter_account_mismatch",
                                       "Encounter account does not match the authenticated user.")
                def receipt(value: dict[str, Any]) -> dict[str, Any]:
                    return {"service_id": self.state["service_id"], "username": username,
                            "encounter": copy.deepcopy(value)}
                encounters = user["battle"].get("encounters", {})
                if not isinstance(encounters, dict):
                    raise ServiceError(409, "invalid_encounters", "Stored encounters are invalid.")
                encounter = encounters.get(encounter_id)
                if method == "PUT":
                    mode, opponent_name = body.get("mode"), body.get("opponent")
                    if mode not in ("quick", "ranked", "friendly", "challenge", "rematch") or \
                            not isinstance(opponent_name, str) or opponent_name == username:
                        raise ServiceError(400, "invalid_encounter", "Invalid mode or opponent.")
                    if encounter is not None:
                        if encounter["mode"] != mode or encounter["opponent"] != opponent_name:
                            raise ServiceError(409, "encounter_conflict",
                                               "Encounter identifier already used.")
                        return 200, receipt(encounter)
                    opponent = self.state["users"].get(opponent_name)
                    team = opponent["battle"].get("team") if opponent is not None else None
                    own_team = user["battle"].get("team")
                    if not isinstance(own_team, list) or not own_team or \
                            not isinstance(team, list) or not team or \
                            len(own_team) > 3 or len(team) > 3 or \
                            any(not _valid_monster(member) or member["level"] == 0
                                for member in own_team + team):
                        raise ServiceError(404, "battle_team_missing", "Both players need a battle team.")
                    encounter = {"id": encounter_id, "mode": mode, "opponent": opponent_name,
                                 "team": copy.deepcopy(team), "own_team": copy.deepcopy(own_team),
                                 "status": "active",
                                 "created_at": _now()}
                    encounters[encounter_id] = encounter
                    user["battle"]["encounters"] = encounters
                    self._persist()
                    return 201, receipt(encounter)
                if encounter is None:
                    raise ServiceError(404, "encounter_missing", "Battle encounter not found.")
                if method == "GET":
                    return 200, receipt(encounter)
                if method == "POST":
                    result = body.get("result")
                    if result not in ("win", "loss", "draw"):
                        raise ServiceError(400, "invalid_result", "Invalid battle result.")
                    if encounter["status"] == "complete":
                        if encounter["result"] != result:
                            raise ServiceError(409, "result_conflict", "A different result was recorded.")
                        return 200, receipt(encounter)
                    if encounter["status"] != "active":
                        raise ServiceError(409, "invalid_encounter", "Stored encounter is invalid.")
                    opponent_name = encounter["opponent"]
                    opponent = self.state["users"].get(opponent_name)
                    if opponent is None or opponent is user:
                        raise ServiceError(409, "opponent_missing",
                                           "Battle opponent is no longer available.")
                    ranks = {entry["username"]: index + 1
                             for index, entry in enumerate(self._battle_ranking())}
                    opponent_id = opponent["island_id"]
                    encounter["result"] = result
                    encounter["status"] = "complete"
                    if encounter["mode"] in BATTLE_RANKED_MODES:
                        rank_change, opponent_rank_change = self._update_battle_ratings(
                            user, opponent, result)
                    else:
                        rank_change, opponent_rank_change = 0, 0
                        user["battle"]["rank_change"] = 0
                        opponent["battle"]["rank_change"] = 0
                    inverse_result = {"win": "loss", "loss": "win", "draw": "draw"}[result]
                    self._record_battle(user, result, encounter["mode"], opponent_name)
                    user["battle"]["log"][-1].update({
                        "rank": ranks[opponent_name], "id": opponent_id,
                        "rank_change": rank_change, "encounter": encounter_id})
                    self._record_battle(opponent, inverse_result, encounter["mode"], username)
                    opponent["battle"]["log"][-1].update({
                        "rank": ranks[username], "id": user["island_id"],
                        "rank_change": opponent_rank_change, "encounter": encounter_id})
                    self._persist()
                    return 200, receipt(encounter)
            if route == "/battles/records" and method == "POST":
                # The server records only a result explicitly supplied by the game client.
                result = body.get("result")
                if result not in ["win", "loss", "draw"]:
                    raise ServiceError(400, "invalid_result", "result must be win, loss, or draw.")
                self._record_battle(user, result, str(body.get("mode", "local"))[:24])
                self._persist()
                return 201, {"record": user["battle"]}
            if route == "/battles/matches" and method == "POST":
                mode = body.get("mode")
                if mode not in ["quick", "ranked", "friendly", "challenge"]:
                    raise ServiceError(400, "invalid_mode", "Unsupported local battle mode.")
                opponent = body.get("opponent")
                if mode in ["friendly", "challenge"]:
                    if not isinstance(opponent, str) or opponent == username or \
                            opponent not in self.state["users"]:
                        raise ServiceError(404, "opponent_missing", "A different local account is required.")
                else:
                    opponents = [name for name in self.state["users"] if name != username]
                    opponent = sorted(opponents, key=str.casefold)[0] if opponents else None
                match = {
                    "id": secrets.token_hex(8), "mode": mode, "players": [username, opponent]
                    if opponent else [username],
                    "status": "ready" if opponent else "waiting",
                    "created_at": _now(), "results": {},
                }
                self.state["matches"].append(match)
                self._persist()
                return 201, {"match": match, "simulation": True}
            if route == "/battles/matches" and method == "GET":
                return 200, {"matches": [match for match in self.state["matches"]
                                         if username in match["players"]]}
            if len(parts) == 3 and parts[0] == "battles" and parts[1] == "matches":
                match = next((entry for entry in self.state["matches"]
                              if entry["id"] == parts[2]), None)
                if match is None or username not in match["players"]:
                    raise ServiceError(404, "match_missing", "Local match not found.")
                if method == "GET":
                    return 200, {"match": match, "simulation": True}
                if method == "POST":
                    result = body.get("result")
                    if result not in ["win", "loss", "draw"]:
                        raise ServiceError(400, "invalid_result", "result must be win, loss, or draw.")
                    if username in match["results"]:
                        raise ServiceError(409, "result_submitted", "A result was already submitted.")
                    match["results"][username] = result
                    self._record_battle(user, result, match["mode"])
                    if len(match["players"]) == len(match["results"]):
                        match["status"] = "complete"
                    self._persist()
                    return 200, {"match": match, "simulation": True}
            if route == "/ranking" and method == "GET":
                ranking = [
                    {"rank": index + 1, "username": entry["username"], "display_name": entry["profile"]["display_name"],
                     "rating": entry["battle"]["rating"], "wins": entry["battle"]["wins"],
                     "losses": entry["battle"]["losses"], "id": entry["island_id"]}
                    for index, entry in enumerate(self._battle_ranking())]
                return 200, {"entries": ranking,
                             "own": copy.deepcopy(next(entry for entry in ranking if entry["username"] == username))}

            if route == "/friends" and method == "GET":
                return 200, {"friends": user["friends"]}
            if route == "/friends" and method == "POST":
                friend = body.get("username")
                if isinstance(friend, str) and friend not in self.state["users"]:
                    friend = next((name for name, entry in self.state["users"].items()
                                   if entry["island_id"] == friend), friend)
                if not isinstance(friend, str) or friend not in self.state["users"] or friend == username:
                    raise ServiceError(404, "friend_missing", "A different local account is required.")
                if friend in user["friends"]:
                    raise ServiceError(409, "friend_exists", "This local account is already on the list.")
                if len(user["friends"]) >= 10:
                    raise ServiceError(409, "friend_limit", "The local friend list is limited to 10 accounts.")
                user["friends"].append(friend)
                self._persist()
                return 201, {"friends": user["friends"], "friend": friend,
                             "id": self.state["users"][friend]["island_id"]}
            if len(parts) == 2 and parts[0] == "friends" and method == "DELETE":
                friend = unquote(parts[1])
                if friend not in user["friends"]:
                    raise ServiceError(404, "friend_missing", "Friend not found.")
                user["friends"].remove(friend)
                self._persist()
                return 200, {"friends": user["friends"]}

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

            island = self._island(user)
            if route == "/island" and method == "GET":
                return 200, {"id": user["island_id"], "username": username,
                             "display_name": user["profile"]["display_name"],
                             "snapshot": island["snapshot"], "likes": island["likes"],
                             "visits": island["visits"], "my_visits": island["my_visits"],
                             "favorites": len(island["favorites"]),
                             "boxes": island["box_taken"]}
            if route == "/island" and method == "PUT":
                snapshot = body.get("snapshot")
                supplied_points = body.get("standard_points")
                if supplied_points is not None and (type(supplied_points) is not int or
                        not 0 <= supplied_points <= ISLAND_PROGRESS_MAX):
                    raise ServiceError(400, "invalid_island_progress", "Invalid standard progress.")
                day = None
                if snapshot is not None:
                    _object(snapshot, "snapshot")
                    if len(json.dumps(snapshot)) > 128_000:
                        raise ServiceError(400, "invalid_island",
                                           "snapshot must be an object under 128 KB.")
                    self._validate_island_snapshot(snapshot)
                    day = snapshot.get("day")
                    if day is not None and (type(day) is not int or day < 0):
                        raise ServiceError(400, "invalid_island_day",
                                           "day must be a nonnegative integer.")
                old_day = island["box_day"]
                if day is not None and old_day is not None and day < old_day:
                    raise ServiceError(409, "stale_island_day", "Island snapshot is from an earlier day.")
                # 岛屿宝箱位图（原生 `Map_boxGetData` 的 25 位）：客户端上传自己的，
                # 访问者开箱时由 `POST /islands/{id}/box` 改它，两边看的是同一份。
                if isinstance(body.get("boxes"), int) and not isinstance(body.get("boxes"), bool):
                    if not 0 <= body["boxes"] < (1 << 25):
                        raise ServiceError(400, "invalid_island_boxes",
                                           "boxes must be a 25-bit integer.")
                if island["standard_points"] is None and supplied_points is not None:
                    island["standard_points"] = supplied_points
                island["snapshot"] = snapshot
                self._refresh_island_level(island)
                if isinstance(body.get("boxes"), int) and not isinstance(body.get("boxes"), bool):
                    if day is not None and old_day is not None and day > old_day:
                        island["box_taken"] = body["boxes"]
                    else:
                        island["box_taken"] |= body["boxes"]
                    if day is not None:
                        island["box_day"] = day
                self._persist()
                # 回执与 `GET /island` 同形：客户端发完自己的快照就能直接渲染信息卡。
                return 200, {"saved": True, "id": user["island_id"], "username": username,
                             "display_name": user["profile"]["display_name"],
                             "snapshot": island["snapshot"],
                             "standard_points": island["standard_points"],
                             "likes": island["likes"], "visits": island["visits"],
                             "my_visits": island["my_visits"],
                             "favorites": len(island["favorites"])}
            if route == "/island/progress" and method == "POST":
                if idempotency_key is None:
                    raise ServiceError(400, "invalid_transaction", "A progress transaction identifier is required.")
                status, receipt = self._transactional_mutation(
                    username, method, route, body, idempotency_key, expected_service_id,
                    "island_progress_transactions",
                    lambda: self._settle_island_progress(user, body))
                if status == 200:
                    receipt["result"]["standard_points"] = self._island(user)["standard_points"]
                return status, receipt
            if route == "/island/visits" and method == "GET":
                return 200, {"visits": island["visited"]}
            if route == "/island/logs" and method == "GET":
                # 我访问过与来访过的岛统一按时间倒序显示；客户端不用逐条查询公开资料。
                entries = []
                for history in ("log", "visited"):
                    for entry in island[history]:
                        target = self.state["users"].get(entry["username"])
                        if target is None:
                            continue
                        row = self._island_summary(str(target["island_id"]), target)
                        row["at"] = entry["at"]
                        entries.append(row)
                entries.sort(key=lambda entry: entry["at"], reverse=True)
                return 200, {"logs": entries[:MAX_ISLAND_LOG]}
            if route == "/island/favorites" and method == "GET":
                return 200, {"favorites": self._island_favorites(island)}
            if route == "/island/favorites" and method == "POST":
                # 原生靠输入对方的电话号码加喜欢（`Net_favorite_1REQUEST`）；本地替身按
                # 服务端分配的 11 位未知岛编号找账户。
                island_id = body.get("id")
                if not _valid_island_id(island_id):
                    raise ServiceError(400, "invalid_island_id",
                                       "id must be an 11-digit island number.")
                if island_id == user["island_id"]:
                    raise ServiceError(400, "self_favorite",
                                       "You cannot favorite your own island.")
                target = self._find_by_island_id(island_id)
                if target is None or self._island(target)["snapshot"] is None:
                    raise ServiceError(404, "island_missing", "Island not found.")
                if island_id in island["favorites"]:
                    raise ServiceError(409, "already_favorite",
                                       "This island is already in the favorite list.")
                if len(island["favorites"]) >= MAX_ISLAND_FAVORITES:
                    raise ServiceError(409, "favorite_limit",
                                       "The favorite list holds ten islands.")
                island["favorites"].append(island_id)
                self._persist()
                return 201, {"favorites": self._island_favorites(island)}
            if len(parts) == 3 and parts[0] == "island" and parts[1] == "favorites" and \
                    method == "DELETE":
                island_id = unquote(parts[2])
                kept = [entry for entry in island["favorites"] if entry != island_id]
                if len(kept) == len(island["favorites"]):
                    raise ServiceError(404, "favorite_missing",
                                       "This island is not in the favorite list.")
                island["favorites"] = kept
                self._persist()
                return 200, {"favorites": self._island_favorites(island)}
            if route == "/islands" and method == "GET":
                return 200, {"islands": [self._island_summary(entry["island_id"], entry)
                                         for name, entry in self.state["users"].items()
                                         if name != username and entry["island"]["snapshot"] is not None]}
            if len(parts) == 2 and parts[0] == "islands" and method == "GET":
                # 只读资料：不计数、不写日志（原生 `Net_unknown_3REQUEST(id, 0, 0)`）。
                island_id, target = self._island_target(parts[1])
                return 200, {"island": self._island_summary(island_id, target),
                             "snapshot": target["island"]["snapshot"],
                             "boxes": self._island(target)["box_taken"],
                             "liked": username in self._island(target)["liked_by"],
                             "favorite": island_id in island["favorites"]}
            if len(parts) == 3 and parts[0] == "islands" and parts[2] == "box-claim" and \
                    method == "POST":
                if idempotency_key is None:
                    raise ServiceError(400, "invalid_transaction", "A box transaction identifier is required.")
                return self._transactional_mutation(
                    username, method, route, body, idempotency_key, expected_service_id,
                    "island_box_transactions", lambda: self._claim_island_box(parts[1], body))
            if len(parts) == 3 and parts[0] == "islands" and parts[2] == "box" and \
                    method == "POST":
                # 原生包 293（`Net_boxStateREQUEST`）：在别人岛上开箱后上报，改的是岛主的位图。
                island_id, target = self._island_target(parts[1])
                taken = self._island(target)
                map_id = body.get("map")
                if isinstance(map_id, bool) or not isinstance(map_id, int) or \
                        not ISLAND_MAP_FIRST <= map_id <= ISLAND_MAP_LAST:
                    raise ServiceError(400, "invalid_island_map",
                                       "map must be an island map number (97-121).")
                day = body.get("day")
                if day is not None and (type(day) is not int or day < 0):
                    raise ServiceError(400, "invalid_island_day",
                                       "day must be a nonnegative integer.")
                if day is not None and day != taken["box_day"]:
                    raise ServiceError(409, "stale_island_day", "Island day changed before the box update.")
                taken["box_taken"] = int(taken["box_taken"]) | (1 << (map_id - ISLAND_MAP_FIRST))
                self._persist()
                return 200, {"boxes": taken["box_taken"]}
            if len(parts) == 3 and parts[0] == "islands" and parts[2] == "visit" and \
                    method == "POST":
                # 进入某人的未知岛（原生 `Net_unknown_3REQUEST(id, 0, 1)`）：两边计数、记两边日志。
                island_id, target = self._island_target(parts[1])
                visiting = self._island(target)
                if island_id == user["island_id"]:
                    return 200, {"island": self._island_summary(island_id, target),
                                 "snapshot": target["island"]["snapshot"],
                                 "boxes": visiting["box_taken"], "self": True,
                                 "service_id": self.state["service_id"]}
                now = _now()
                visiting["visits"] += 1
                visiting["visited"] = (visiting["visited"] + [{"username": username, "at": now}]) \
                    [-MAX_ISLAND_LOG:]
                island["my_visits"] += 1
                owner = str(target["username"])
                island["log"] = (island["log"] + [{"username": owner, "at": now}]) \
                    [-MAX_ISLAND_LOG:]
                self._persist()
                return 200, {"island": self._island_summary(island_id, target),
                             "snapshot": target["island"]["snapshot"],
                             "boxes": visiting["box_taken"],
                             "my_visits": island["my_visits"],
                             "service_id": self.state["service_id"]}
            if len(parts) == 3 and parts[0] == "islands" and parts[2] == "like" and method == "POST":
                island_id, target = self._island_target(parts[1])
                liking = self._island(target)
                if island_id == user["island_id"]:
                    raise ServiceError(400, "self_like", "You cannot like your own island.")
                if username in liking["liked_by"]:
                    raise ServiceError(409, "already_liked", "You already liked this local island.")
                liking["liked_by"].append(username)
                liking["likes"] += 1
                self._persist()
                return 200, {"likes": liking["likes"]}

            if route == "/cash" and method == "GET":
                return 200, {"balance": user["cash"]["balance"], "ledger": user["cash"]["ledger"],
                             "payment": "simulated-only"}
            if route == "/cash/test-credit" and method == "POST":
                if not body.get("confirm_simulation") is True:
                    raise ServiceError(400, "confirmation_required", "Confirm this is a simulated test credit.")
                amount = _positive_int(body.get("amount"), "amount", 100_000)
                user["cash"]["balance"] += amount
                user["cash"]["ledger"].append({"kind": "simulated-credit", "amount": amount,
                                               "created_at": _now()})
                self._persist()
                return 201, {"balance": user["cash"]["balance"], "simulated": True}
            if route == "/cash/purchase" and method == "POST":
                raise ServiceError(501, "payment_disabled",
                                   "Real-money and Cash purchases are disabled in this local service.")

        raise ServiceError(404, "not_found", "Route not found.")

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

    @staticmethod
    def _island(user: dict[str, Any]) -> dict[str, Any]:
        """取账户的未知岛记录，顺便补齐旧数据文件缺的字段。"""
        island = user.setdefault("island", {})
        if not isinstance(island, dict):
            raise RuntimeError("Local service data has an invalid island record.")
        for key, default in ISLAND_DEFAULTS.items():
            island.setdefault(key, copy.deepcopy(default))
        return island

    @staticmethod
    def _refresh_island_level(island: dict[str, Any]) -> None:
        points = island["standard_points"]
        snapshot = island["snapshot"]
        if points is None or not isinstance(snapshot, dict):
            return
        remaining, level = points, 1
        while level < ISLAND_LEVEL_MAX and remaining >= 20 * level:
            remaining -= 20 * level
            level += 1
        if points >= ISLAND_PROGRESS_MAX:
            remaining = 20 * ISLAND_LEVEL_MAX
        snapshot["level"] = level
        snapshot["experience"] = [remaining, 20 * level]

    def _settle_island_progress(self, user: dict[str, Any],
                                body: dict[str, Any]) -> tuple[int, dict[str, Any]]:
        if not _valid_island_id(body.get("island_id")):
            raise ServiceError(400, "invalid_island_id", "Invalid island identifier.")
        island_id = body["island_id"]
        map_id = body.get("map")
        if type(map_id) is not int or not ISLAND_MAP_FIRST <= map_id <= ISLAND_MAP_LAST:
            raise ServiceError(400, "invalid_island_map", "Invalid island battle map.")
        island = self._island(user)
        if island["standard_points"] is None:
            raise ServiceError(409, "island_progress_uninitialized", "Island progress is not initialized.")
        award = 5 if island_id == user["island_id"] else 7
        island["standard_points"] = min(ISLAND_PROGRESS_MAX, island["standard_points"] + award)
        self._refresh_island_level(island)
        return 200, {"island_id": island_id, "map": map_id, "award": award,
                     "standard_points": island["standard_points"]}

    def _find_by_island_id(self, island_id: str) -> dict[str, Any] | None:
        current = self.state["users"].get(island_id)
        if current is not None and current.get("save_id_account") and \
                current.get("island_id") == island_id:
            return current
        return next((user for user in self.state["users"].values()
                     if user.get("island_id") == island_id), None)

    def _island_target(self, raw_id: str) -> tuple[str, dict[str, Any]]:
        """按未知岛编号找人：返回值第一项就是编号本身（客户端只认编号，不认账户名）。"""
        island_id = unquote(raw_id)
        target = self._find_by_island_id(island_id)
        if target is None or self._island(target)["snapshot"] is None:
            raise ServiceError(404, "island_missing", "Island not found.")
        return island_id, target

    def _island_favorites(self, island: dict[str, Any]) -> list[dict[str, Any]]:
        result = []
        for island_id in island["favorites"]:
            target = self._find_by_island_id(island_id)
            if target is not None and self._island(target)["snapshot"] is not None:
                result.append(self._island_summary(island_id, target))
        return result

    @staticmethod
    def _validate_island_snapshot(snapshot: dict[str, Any]) -> None:
        """只校验客户端自报的等级进度；其余键按不透明负载保存。"""
        level = snapshot.get("level")
        if level is not None and (isinstance(level, bool) or not isinstance(level, int) or
                                  not 1 <= level <= ISLAND_LEVEL_MAX):
            raise ServiceError(400, "invalid_island",
                               f"level must be an integer from 1 to {ISLAND_LEVEL_MAX}.")
        experience = snapshot.get("experience")
        if experience is not None:
            valid = isinstance(experience, list) and len(experience) == 2 and \
                all(isinstance(value, int) and not isinstance(value, bool) and value >= 0
                    for value in experience) and experience[1] > 0
            if not valid:
                raise ServiceError(400, "invalid_island",
                                   "experience must be [current, threshold] nonnegative integers.")

    @staticmethod
    def _island_summary(island_id: str, user: dict[str, Any]) -> dict[str, Any]:
        island = user["island"]
        snapshot = island["snapshot"] if isinstance(island.get("snapshot"), dict) else {}
        level = snapshot.get("level")
        experience = snapshot.get("experience")
        return {"id": island_id, "username": user["username"],
                "display_name": user["profile"]["display_name"],
                "likes": island["likes"], "visits": island["visits"],
                "my_visits": island["my_visits"],
                "level": level if isinstance(level, int) and not isinstance(level, bool) else None,
                "experience": experience if isinstance(experience, list) and len(experience) == 2
                else None}

    def _battle_ranking(self) -> list[dict[str, Any]]:
        return sorted(self.state["users"].values(),
                      key=lambda entry: (-entry["battle"]["rating"], -entry["battle"]["wins"],
                                         entry["battle"]["losses"],
                                         entry["username"].casefold()))

    @staticmethod
    def _elo_rating_delta(rating: int, opponent_rating: int, result: str) -> int:
        # Native sends this signed value from its server; K=32 is the local service rule.
        score = {"win": 1.0, "draw": 0.5, "loss": 0.0}.get(result)
        if score is None:
            raise ValueError(f"Unsupported Elo result: {result}")
        rating_gap = (opponent_rating - rating) / BATTLE_RATING_SCALE
        if rating_gap >= 0:
            odds = 10.0 ** -rating_gap
            expected = odds / (1.0 + odds)
        else:
            odds = 10.0 ** rating_gap
            expected = 1.0 / (1.0 + odds)
        return int(round(BATTLE_RATING_K_FACTOR * (score - expected)))

    @classmethod
    def _update_battle_ratings(
            cls, user: dict[str, Any], opponent: dict[str, Any], result: str) -> tuple[int, int]:
        user_battle = user["battle"]
        opponent_battle = opponent["battle"]
        user_rating = user_battle["rating"]
        opponent_rating = opponent_battle["rating"]
        change = cls._elo_rating_delta(user_rating, opponent_rating, result)
        if change > 0:
            change = min(change, opponent_rating, MAX_BATTLE_RATING - user_rating)
        elif change < 0:
            change = -min(-change, user_rating, MAX_BATTLE_RATING - opponent_rating)
        user_change = change
        opponent_change = -change
        user_battle["rating"] = user_rating + user_change
        opponent_battle["rating"] = opponent_rating + opponent_change
        user_battle["rank_change"] = user_change
        opponent_battle["rank_change"] = opponent_change
        return user_change, opponent_change

    @staticmethod
    def _empty_battle_mode_counts() -> dict[str, dict[str, int]]:
        return {mode: {"wins": 0, "losses": 0} for mode in ("ranked", "friendly", "offline")}

    @classmethod
    def _battle_mode_counts(cls, battle: dict[str, Any]) -> dict[str, Any] | None:
        if "mode_counts" in battle:
            return copy.deepcopy(battle["mode_counts"])
        if sum(battle[key] for key in ("wins", "losses", "draws")) != len(battle["log"]):
            return None
        counts = cls._empty_battle_mode_counts()
        for record in battle["log"]:
            if not isinstance(record, dict) or not isinstance(record.get("mode"), str) or \
                    record.get("result") not in ("win", "loss", "draw"):
                return None
            cls._add_battle_mode_count(counts, record["mode"], record["result"])
        return counts

    @staticmethod
    def _add_battle_mode_count(counts: dict[str, Any], mode: str, result: str) -> None:
        # Types 5, 6, 8 and 9 share the native ranked-result group.
        group = BATTLE_MODE_GROUPS.get(mode)
        if group is not None and result in ("win", "loss"):
            counts[group]["wins" if result == "win" else "losses"] += 1

    @classmethod
    def _record_battle(cls, user: dict[str, Any], result: str, mode: str, opponent: str = "") -> None:
        battle = user["battle"]
        counts = cls._battle_mode_counts(battle)
        if counts is not None:
            cls._add_battle_mode_count(counts, mode, result)
        battle["mode_counts"] = counts
        if result == "win":
            battle["wins"] += 1
        elif result == "loss":
            battle["losses"] += 1
        else:
            battle["draws"] += 1
        record = {"result": result, "mode": mode, "at": _now()}
        if opponent:
            record["opponent"] = opponent
        battle["log"].append(record)
        battle["log"] = battle["log"][-100:]


class LocalServiceServer(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def __init__(self, address: tuple[str, int], service: LocalService):
        super().__init__(address, RequestHandler)
        self.service = service


class RequestHandler(BaseHTTPRequestHandler):
    server: LocalServiceServer
    protocol_version = "HTTP/1.1"

    def log_message(self, _format: str, *args: Any) -> None:
        if os.environ.get("BATTLEMONSTER_SERVICE_LOG"):
            super().log_message(_format, *args)

    def _send(self, status: int, payload: dict[str, Any]) -> None:
        encoded = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(encoded)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self._cors_headers()
        self.end_headers()
        self.wfile.write(encoded)

    def _cors_headers(self) -> None:
        # Web 导出的页面与本地服务不同源（游戏在 80xx，服务在 8765）：预检与
        # 实际请求都要求这些响应头，否则 Web 版永远连不上本地服务。
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Headers",
                         "Content-Type, Authorization, Idempotency-Key, X-Service-Id")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, OPTIONS")
        self.send_header("Access-Control-Max-Age", "600")

    def do_OPTIONS(self) -> None:
        self.send_response(204)
        self._cors_headers()
        self.send_header("Content-Length", "0")
        self.end_headers()

    def _handle(self) -> None:
        try:
            parsed = urlsplit(self.path)
            if parsed.path != "/api/v1/health" and not parsed.path.startswith(API_PREFIX + "/"):
                raise ServiceError(404, "not_found", "Route not found.")
            if parsed.path.startswith(API_PREFIX + "/") and ".." in parsed.path:
                raise ServiceError(400, "invalid_path", "Invalid API path.")
            body: Any = {}
            if self.command in ["POST", "PUT", "PATCH"]:
                length_text = self.headers.get("Content-Length", "")
                if not length_text.isdigit():
                    raise ServiceError(411, "length_required", "Content-Length is required.")
                length = int(length_text)
                if length > MAX_BODY:
                    raise ServiceError(413, "body_too_large", "Request body exceeds 1 MB.")
                raw = self.rfile.read(length)
                try:
                    body = json.loads(raw.decode("utf-8")) if raw else {}
                except (UnicodeError, json.JSONDecodeError) as error:
                    raise ServiceError(400, "invalid_json", "Request body must be valid UTF-8 JSON.") from error
            auth = self.headers.get("Authorization", "")
            token = auth[7:] if auth.startswith("Bearer ") else None
            status, response = self.server.service.request(
                self.command, parsed.path, body, token, parsed.query,
                self.headers.get("Idempotency-Key"), self.headers.get("X-Service-Id"))
            self._send(status, response)
        except ServiceError as error:
            self._send(error.status, {"error": error.code, "message": str(error)})
        except (BrokenPipeError, ConnectionResetError):
            return
        except Exception as error:
            self._send(500, {"error": "internal_error", "message": "Local service request failed."})
            if os.environ.get("BATTLEMONSTER_SERVICE_LOG"):
                raise error

    do_GET = _handle
    do_POST = _handle
    do_PUT = _handle
    do_DELETE = _handle


def main() -> None:
    default_data_dir = Path(os.environ.get("LOCALAPPDATA", Path.home() / ".local" / "share")) \
        / "BattleMonster" / "local-service"
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", default="127.0.0.1",
                        help="must be a loopback address (default: 127.0.0.1)")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--data-dir", type=Path, default=default_data_dir)
    parser.add_argument("--shared", action="store_true",
                        help="disable local-only simulation writes for an HTTPS-proxied shared service")
    args = parser.parse_args()
    if args.host not in ["127.0.0.1", "::1", "localhost"]:
        parser.error("this service is loopback-only; use 127.0.0.1 or ::1")
    if not 0 <= args.port <= 65535:
        parser.error("port must be in range 0-65535")
    service = LocalService(args.data_dir, shared=args.shared)
    server = LocalServiceServer((args.host, args.port), service)
    print(f"BattleMonster local service listening at http://{args.host}:{server.server_port}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
