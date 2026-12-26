from __future__ import annotations

import uuid
from typing import Any

from pydantic import AliasChoices, BaseModel, ConfigDict, Field


class PairRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    pairing_code: str = Field(
        validation_alias=AliasChoices("pairing_code", "pairingCode"),
        min_length=3,
        max_length=64,
    )
    device_id: str = Field(
        default="",
        validation_alias=AliasChoices("device_id", "deviceId"),
        max_length=128,
    )
    device_name: str = Field(
        default="POS Terminal",
        validation_alias=AliasChoices("device_name", "deviceName", "name"),
        max_length=120,
    )
    platform: str = Field(default="unknown", max_length=32)


class PinLoginRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    restaurant_id: uuid.UUID = Field(
        validation_alias=AliasChoices("restaurant_id", "restaurantId")
    )
    pin: str = Field(min_length=4, max_length=6)
    username: str | None = Field(default=None, max_length=64)
    device_id: str = Field(
        default="",
        validation_alias=AliasChoices("device_id", "deviceId"),
        max_length=128,
    )


class PasswordLoginRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    restaurant_id: uuid.UUID = Field(
        validation_alias=AliasChoices("restaurant_id", "restaurantId")
    )
    username: str = Field(min_length=1, max_length=64)
    password: str = Field(min_length=1, max_length=256)
    device_id: str = Field(
        default="",
        validation_alias=AliasChoices("device_id", "deviceId"),
        max_length=128,
    )


class RefreshRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    refresh_token: str = Field(
        validation_alias=AliasChoices("refresh_token", "refreshToken"),
        min_length=16,
    )
    device_id: str | None = Field(
        default=None,
        validation_alias=AliasChoices("device_id", "deviceId"),
        max_length=128,
    )


class LogoutRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    refresh_token: str | None = Field(
        default=None,
        validation_alias=AliasChoices("refresh_token", "refreshToken"),
    )


class AccountUpsertRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    id: uuid.UUID | None = None
    username: str = Field(min_length=3, max_length=64, pattern=r"^[a-zA-Z0-9._-]+$")
    display_name: str = Field(
        validation_alias=AliasChoices("display_name", "displayName"),
        min_length=1,
        max_length=80,
    )
    role: str = Field(pattern=r"^(admin|manager|waiter|cashier|kitchen)$")
    pin: str | None = Field(default=None, pattern=r"^\d{4,6}$")
    password: str | None = Field(default=None, min_length=6, max_length=128)
    is_active: bool = Field(
        default=True, validation_alias=AliasChoices("is_active", "isActive")
    )
    permissions: dict[str, Any] | None = None
