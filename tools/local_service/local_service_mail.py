"""Mail routes for the local compatibility service."""

from __future__ import annotations

import copy
import hashlib
import re
import secrets
import time
from collections.abc import Callable
from typing import Any
from local_service_common import DAILY_MAIL_GIFTS, ServiceError, _now, _valid_island_id, _valid_mail_gift

class MailRoutes:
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

    def _request_mail(
            self, method: str, route: str, body: dict[str, Any], username: str,
            user: dict[str, Any], params: dict[str, list[str]], parts: list[str],
            idempotency_key: str | None, expected_service_id: str | None
            ) -> tuple[int, dict[str, Any]] | None:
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
        return None
