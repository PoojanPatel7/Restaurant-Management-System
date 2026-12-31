from __future__ import annotations

import uuid
from typing import Any

from pydantic import AliasChoices, BaseModel, ConfigDict, Field


class OpenTableRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    guest_count: int = Field(
        default=2,
        ge=1,
        le=50,
        validation_alias=AliasChoices("guest_count", "guestCount"),
    )
    customer_note: str = Field(
        default="",
        max_length=300,
        validation_alias=AliasChoices("customer_note", "customerNote"),
    )


class RotatePinRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    disconnect_existing_guests: bool = Field(
        default=False,
        validation_alias=AliasChoices(
            "disconnect_existing_guests", "disconnectExistingGuests"
        ),
    )


class TransferTableRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    target_table_id: uuid.UUID = Field(
        validation_alias=AliasChoices("target_table_id", "targetTableId")
    )


class CloseSessionRequest(BaseModel):
    reason: str = Field(default="Session completed", max_length=200)


class PreBookTableRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    guest_name: str = Field(
        default="",
        max_length=120,
        validation_alias=AliasChoices("guest_name", "guestName"),
    )
    booking_time: str = Field(
        default="",
        max_length=64,
        validation_alias=AliasChoices("booking_time", "bookingTime"),
    )
    note: str = Field(default="", max_length=300)


class KotCreateRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    idempotency_key: uuid.UUID = Field(
        validation_alias=AliasChoices("idempotency_key", "idempotencyKey")
    )
    session_id: uuid.UUID | None = Field(
        default=None, validation_alias=AliasChoices("session_id", "sessionId")
    )
    table_id: uuid.UUID | None = Field(
        default=None, validation_alias=AliasChoices("table_id", "tableId")
    )
    table_code: str | None = Field(
        default=None, validation_alias=AliasChoices("table_code", "tableCode")
    )
    source: str = Field(
        default="table",
        pattern=r"^(table|customerSelfOrder|takeawayDirectBill)$",
    )
    items: list[dict[str, Any]] = Field(min_length=1, max_length=150)
    notes: str = Field(default="", max_length=300)


class KotStatusRequest(BaseModel):
    status: str = Field(pattern=r"^(newOrder|preparing|ready|served|voided)$")


class KotVoidItemRequest(BaseModel):
    reason: str = Field(min_length=2, max_length=300)


class BillCreateRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    idempotency_key: uuid.UUID = Field(
        validation_alias=AliasChoices("idempotency_key", "idempotencyKey")
    )
    order_type: str = Field(
        default="directCounter",
        pattern=r"^(table|directCounter|takeaway)$",
        validation_alias=AliasChoices("order_type", "orderType"),
    )
    session_id: uuid.UUID | None = Field(
        default=None, validation_alias=AliasChoices("session_id", "sessionId")
    )
    table_id: uuid.UUID | None = Field(
        default=None, validation_alias=AliasChoices("table_id", "tableId")
    )
    table_code: str | None = Field(
        default=None, validation_alias=AliasChoices("table_code", "tableCode")
    )
    items: list[dict[str, Any]] | None = None
    gst_enabled: bool = Field(
        default=True, validation_alias=AliasChoices("gst_enabled", "gstEnabled")
    )
    discount_type: str = Field(
        default="none",
        pattern=r"^(none|flatInr|percent)$",
        validation_alias=AliasChoices("discount_type", "discountType"),
    )
    discount_value: float = Field(
        default=0.0,
        validation_alias=AliasChoices("discount_value", "discountValue"),
    )
    payment_mode: str = Field(
        default="cash",
        pattern=r"^(cash|upi|card|split)$",
        validation_alias=AliasChoices("payment_mode", "paymentMode"),
    )
    cash_received: float = Field(
        default=0.0, validation_alias=AliasChoices("cash_received", "cashReceived")
    )
    split_cash: float = Field(
        default=0.0, validation_alias=AliasChoices("split_cash", "splitCash")
    )
    split_upi: float = Field(
        default=0.0, validation_alias=AliasChoices("split_upi", "splitUpi")
    )
    split_card: float = Field(
        default=0.0, validation_alias=AliasChoices("split_card", "splitCard")
    )
    payment_breakdown: dict[str, float] | None = Field(
        default=None,
        validation_alias=AliasChoices("payment_breakdown", "paymentBreakdown"),
    )
    customer_name: str = Field(
        default="",
        max_length=100,
        validation_alias=AliasChoices("customer_name", "customerName"),
    )
    customer_phone: str = Field(
        default="",
        max_length=24,
        validation_alias=AliasChoices("customer_phone", "customerPhone"),
    )
    notes: str = Field(default="", max_length=300)
    # Optional client-sent totals (validated against server computation to reject tampering)
    subtotal: float | None = None
    total_tax: float | None = Field(
        default=None, validation_alias=AliasChoices("total_tax", "totalTax")
    )
    grand_total: float | None = Field(
        default=None, validation_alias=AliasChoices("grand_total", "grandTotal")
    )


class VoidBillRequest(BaseModel):
    reason: str = Field(min_length=3, max_length=300)


class PublicJoinRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    pin: str = Field(min_length=4, max_length=4, pattern=r"^\d{4}$")
    sig: str | None = Field(default=None, max_length=128)
    turnstile_token: str | None = Field(
        default=None,
        validation_alias=AliasChoices("turnstile_token", "turnstileToken"),
    )


class PublicOrderRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    idempotency_key: uuid.UUID = Field(
        validation_alias=AliasChoices("idempotency_key", "idempotencyKey")
    )
    items: list[dict[str, Any]] = Field(min_length=1, max_length=100)
    note: str = Field(default="", max_length=300)


class PublicWaiterCallRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    sig: str | None = Field(default=None, max_length=128)
    order_ref: str = Field(
        default="",
        max_length=32,
        validation_alias=AliasChoices("order_ref", "orderRef"),
    )
    item_count: int = Field(
        default=0,
        ge=0,
        le=200,
        validation_alias=AliasChoices("item_count", "itemCount"),
    )
    estimated_total: float = Field(
        default=0.0,
        ge=0.0,
        le=1_000_000.0,
        validation_alias=AliasChoices("estimated_total", "estimatedTotal"),
    )
    reason: str = Field(
        default="order_qr_ready",
        pattern=r"^(order_qr_ready|prebooked_help|assistance)$",
    )
    note: str = Field(default="", max_length=200)
