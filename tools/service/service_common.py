"""Constants and validation helpers shared by the service modules."""

from __future__ import annotations

import re
import time
from typing import Any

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
ISLAND_LOCAL_AWARD = 5
ISLAND_LOCAL_WINS_MAX = ISLAND_PROGRESS_MAX // ISLAND_LOCAL_AWARD
# 未知岛账户级字段；旧数据文件缺的键在 `_load` 里按这份默认值补齐。
ISLAND_DEFAULTS = {"snapshot": None, "likes": 0, "visits": 0, "my_visits": 0,
                   "visited": [], "liked_by": [], "favorites": [], "log": [],
                   "box_taken": 0, "box_day": None, "standard_points": None, "local_wins": 0}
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
    except (TypeError, ValueError) as error:
        raise ServiceError(400, "invalid_input", f"{key} must be an integer.") from error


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
