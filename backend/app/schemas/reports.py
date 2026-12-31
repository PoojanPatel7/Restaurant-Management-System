from __future__ import annotations

import uuid
from datetime import datetime
from typing import Any

from pydantic import AliasChoices, BaseModel, ConfigDict, Field


class _ExpenseBaseRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    title: str = Field(min_length=1, max_length=160)
    category: str = Field(default="General", min_length=1, max_length=80)
    amount: float = Field(ge=0, le=10000000)
    payment_mode: str = Field(
        default="cash",
        pattern=r"^(cash|upi|card|split)$",
        validation_alias=AliasChoices("payment_mode", "paymentMode"),
    )
    notes: str = Field(default="", max_length=300)
    expense_date: datetime | None = Field(
        default=None,
        validation_alias=AliasChoices("expense_date", "expenseDate", "date"),
    )


class ExpenseUpsertRequest(_ExpenseBaseRequest):
    id: uuid.UUID | None = None
    idempotency_key: uuid.UUID = Field(
        validation_alias=AliasChoices("idempotency_key", "idempotencyKey")
    )


class ExpenseUpdateRequest(_ExpenseBaseRequest):
    idempotency_key: uuid.UUID | None = Field(
        default=None,
        validation_alias=AliasChoices("idempotency_key", "idempotencyKey"),
    )


class OutboxItemRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    idempotency_key: uuid.UUID = Field(
        validation_alias=AliasChoices("idempotency_key", "idempotencyKey")
    )
    entity: str = Field(pattern=r"^(bill|expense|session_settlement)$")
    op: str = Field(default="create", max_length=32)
    payload: dict[str, Any]


class OutboxBatchRequest(BaseModel):
    items: list[OutboxItemRequest] = Field(min_length=1, max_length=20)


class DeviceUpdateRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    name: str | None = Field(default=None, min_length=1, max_length=120)
    is_print_host: bool | None = Field(
        default=None, validation_alias=AliasChoices("is_print_host", "isPrintHost")
    )
    auto_print_bills: bool | None = Field(
        default=None,
        validation_alias=AliasChoices("auto_print_bills", "autoPrintBills"),
    )
    auto_print_kots: bool | None = Field(
        default=None, validation_alias=AliasChoices("auto_print_kots", "autoPrintKots")
    )
