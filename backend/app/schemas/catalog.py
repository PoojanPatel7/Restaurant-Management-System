from __future__ import annotations

import uuid
from typing import Any

from pydantic import AliasChoices, BaseModel, ConfigDict, Field


class CategoryUpsertRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    id: uuid.UUID | None = None
    name: str = Field(min_length=1, max_length=100)
    sort_order: int = Field(
        default=0, validation_alias=AliasChoices("sort_order", "sortOrder")
    )
    is_active: bool = Field(
        default=True, validation_alias=AliasChoices("is_active", "isActive")
    )


class MenuItemUpsertRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    id: uuid.UUID | None = None
    category_id: uuid.UUID = Field(
        validation_alias=AliasChoices("category_id", "categoryId")
    )
    name: str = Field(min_length=1, max_length=140)
    description: str = Field(default="", max_length=500)
    price: float = Field(ge=0, le=1000000)
    gst_percent: float = Field(
        default=5.0,
        ge=0,
        le=100,
        validation_alias=AliasChoices("gst_percent", "gstPercent"),
    )
    dietary_type: str = Field(
        default="veg",
        pattern=r"^(veg|nonVeg|egg)$",
        validation_alias=AliasChoices("dietary_type", "dietaryType"),
    )
    variants: list[dict[str, Any]] = Field(default_factory=list)
    add_ons: list[dict[str, Any]] = Field(
        default_factory=list, validation_alias=AliasChoices("add_ons", "addOns")
    )
    is_available: bool = Field(
        default=True, validation_alias=AliasChoices("is_available", "isAvailable")
    )
    sku: str = Field(default="", max_length=64)
    prep_time_minutes: int = Field(
        default=12,
        ge=1,
        le=300,
        validation_alias=AliasChoices("prep_time_minutes", "prepTimeMinutes"),
    )
    sort_order: int = Field(
        default=0, validation_alias=AliasChoices("sort_order", "sortOrder")
    )
    is_best_seller: bool = Field(
        default=False, validation_alias=AliasChoices("is_best_seller", "isBestSeller")
    )


class TableUpsertRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    id: uuid.UUID | None = None
    code: str = Field(min_length=1, max_length=16, pattern=r"^[A-Za-z0-9_-]{1,16}$")
    name: str = Field(min_length=1, max_length=80)
    zone: str = Field(default="Main Hall", max_length=64)
    capacity: int = Field(default=4, ge=1, le=50)
    shape: str | None = Field(default=None, max_length=32)
    layout_x: float | None = Field(
        default=None, validation_alias=AliasChoices("layout_x", "layoutX")
    )
    layout_y: float | None = Field(
        default=None, validation_alias=AliasChoices("layout_y", "layoutY")
    )
    layout_rotation_deg: float = Field(
        default=0.0,
        validation_alias=AliasChoices("layout_rotation_deg", "layoutRotationDeg"),
    )
    qr_headline: str = Field(
        default="Scan to Order",
        max_length=80,
        validation_alias=AliasChoices("qr_headline", "qrHeadline"),
    )
    qr_accent_color_hex: str = Field(
        default="#0071E3",
        max_length=16,
        validation_alias=AliasChoices("qr_accent_color_hex", "qrAccentColorHex"),
    )


class ConfigUpdateRequest(BaseModel):
    model_config = ConfigDict(populate_by_name=True)

    name: str | None = Field(default=None, min_length=1, max_length=120)
    tagline: str | None = Field(default=None, max_length=200)
    owner_name: str | None = Field(
        default=None,
        max_length=120,
        validation_alias=AliasChoices("owner_name", "ownerName"),
    )
    email: str | None = Field(default=None, max_length=160)
    website: str | None = Field(default=None, max_length=200)
    logo_base64: str | None = Field(
        default=None,
        max_length=450000,
        validation_alias=AliasChoices("logo_base64", "logoBase64"),
    )
    address: str | None = Field(default=None, max_length=300)
    phone: str | None = Field(default=None, max_length=32)
    gstin: str | None = Field(default=None, max_length=20)
    currency_symbol: str | None = Field(
        default=None,
        max_length=8,
        validation_alias=AliasChoices("currency_symbol", "currencySymbol"),
    )
    gst_enabled_default: bool | None = Field(
        default=None,
        validation_alias=AliasChoices("gst_enabled_default", "gstEnabledByDefault"),
    )
    default_gst_percent: float | None = Field(
        default=None,
        ge=0,
        le=100,
        validation_alias=AliasChoices("default_gst_percent", "defaultGstPercent"),
    )
    printer_paper_size: str | None = Field(
        default=None,
        pattern=r"^(mm58|mm80|a4)$",
        validation_alias=AliasChoices("printer_paper_size", "printerPaperSize"),
    )
    wifi_ssid: str | None = Field(
        default=None, max_length=64, validation_alias=AliasChoices("wifi_ssid", "wifiSsid")
    )
    bill_footer_note: str | None = Field(
        default=None,
        max_length=300,
        validation_alias=AliasChoices("bill_footer_note", "billFooterNote"),
    )
    enable_customer_self_order: bool | None = Field(
        default=None,
        validation_alias=AliasChoices("enable_customer_self_order", "enableCustomerSelfOrder"),
    )
    require_waiter_qr_approval: bool | None = Field(
        default=None,
        validation_alias=AliasChoices("require_waiter_qr_approval", "requireWaiterQrApproval"),
    )
    high_ticket_verify_threshold: float | None = Field(
        default=None,
        ge=0,
        le=1000000,
        validation_alias=AliasChoices(
            "high_ticket_verify_threshold", "highTicketVerifyThreshold"
        ),
    )
    hide_menu_when_closed: bool | None = Field(
        default=None,
        validation_alias=AliasChoices("hide_menu_when_closed", "hideMenuWhenClosed"),
    )
    qr_card_theme: str | None = Field(
        default=None, validation_alias=AliasChoices("qr_card_theme", "qrCardTheme")
    )
    qr_accent_preset: str | None = Field(
        default=None, validation_alias=AliasChoices("qr_accent_preset", "qrAccentPreset")
    )
    qr_show_table_badge: bool | None = Field(
        default=None,
        validation_alias=AliasChoices("qr_show_table_badge", "qrShowTableBadge"),
    )
    custom_menu_url: str | None = Field(
        default=None,
        max_length=300,
        validation_alias=AliasChoices("custom_menu_url", "customMenuUrl"),
    )
    menu_url_mode: str | None = Field(
        default=None,
        pattern=r"^(platform_default|custom_cloudflare)$",
        validation_alias=AliasChoices("menu_url_mode", "menuUrlMode"),
    )
    city: str | None = Field(default=None, min_length=1, max_length=80)
    state_code: str | None = Field(
        default=None,
        pattern=r"^[0-9A-Za-z]{2}$",
        validation_alias=AliasChoices("state_code", "stateCode"),
    )
