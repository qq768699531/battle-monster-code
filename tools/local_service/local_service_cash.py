"""Cash routes for the local compatibility service."""

from __future__ import annotations

from typing import Any

from local_service_common import ServiceError, _now, _positive_int


class CashRoutes:
    def _request_cash(
            self, method: str, route: str, body: dict[str, Any], username: str,
            user: dict[str, Any], params: dict[str, list[str]], parts: list[str],
            idempotency_key: str | None, expected_service_id: str | None
            ) -> tuple[int, dict[str, Any]] | None:
        if route == "/cash" and method == "GET":
            return 200, {"balance": user["cash"]["balance"], "ledger": user["cash"]["ledger"],
                         "payment": "simulated-only"}
        if route == "/cash/test-credit" and method == "POST":
            if body.get("confirm_simulation") is not True:
                raise ServiceError(400, "confirmation_required",
                                   "Confirm this is a simulated test credit.")
            amount = _positive_int(body.get("amount"), "amount", 100_000)
            user["cash"]["balance"] += amount
            user["cash"]["ledger"].append({"kind": "simulated-credit", "amount": amount,
                                           "created_at": _now()})
            self._persist()
            return 201, {"balance": user["cash"]["balance"], "simulated": True}
        if route == "/cash/purchase" and method == "POST":
            raise ServiceError(501, "payment_disabled",
                               "Real-money and Cash purchases are disabled in this local service.")
        return None
