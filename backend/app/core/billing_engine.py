from __future__ import annotations

import re
from dataclasses import dataclass
from decimal import ROUND_HALF_UP, Decimal
from typing import Any

from app.db.models import MenuItem

ZERO = Decimal("0.00")
HUNDRED = Decimal("100.00")
SPLIT_TOLERANCE = Decimal("0.05")
ALLOWED_DISCOUNT_TYPES = frozenset({"none", "flatInr", "percent"})
ALLOWED_PAYMENT_MODES = frozenset({"cash", "upi", "card", "split"})
MAX_PREP_TAGS = 6
MAX_PREP_TAG_LEN = 32
_CANONICAL_PREP_TAGS: dict[str, str] = {
    "jain": "Jain",
    "swaminarayan": "Swaminarayan",
    "no onion/garlic": "No Onion/Garlic",
    "no onion garlic": "No Onion/Garlic",
    "no onion": "No Onion",
    "no garlic": "No Garlic",
    "less spicy": "Less Spicy",
    "medium spicy": "Medium Spicy",
    "extra spicy": "Extra Spicy",
    "kids friendly": "Kids Friendly",
}
_PREP_TAG_ALLOWED_RE = re.compile(r"^[A-Za-z0-9 &/+().'-]+$")


def sanitize_prep_tags(raw_tags: Any) -> list[str]:
    """Validate and normalize dietary/preparation tags (e.g. Jain, Swaminarayan)."""
    if raw_tags is None:
        return []
    if not isinstance(raw_tags, list):
        raise BillingValidationError(400, "Item prepTags must be a list.")

    cleaned: list[str] = []
    seen_lower: set[str] = set()
    for raw in raw_tags:
        if not isinstance(raw, str):
            raise BillingValidationError(400, "Each prepTag must be a text string.")
        normalized = " ".join(raw.strip().split())
        if not normalized:
            continue
        if len(normalized) > MAX_PREP_TAG_LEN:
            normalized = normalized[:MAX_PREP_TAG_LEN].rstrip()
        if not _PREP_TAG_ALLOWED_RE.match(normalized):
            raise BillingValidationError(
                400, f'Invalid characters in prepTag "{normalized}".'
            )
        canonical = _CANONICAL_PREP_TAGS.get(normalized.lower(), normalized)
        key = canonical.lower()
        if key in seen_lower:
            continue
        seen_lower.add(key)
        cleaned.append(canonical)
        if len(cleaned) >= MAX_PREP_TAGS:
            break
    return cleaned


class BillingValidationError(Exception):
    def __init__(self, status_code: int, message: str) -> None:
        super().__init__(message)
        self.status_code = status_code
        self.message = message


def round_money(value: Decimal | int | float | str) -> Decimal:
    d = value if isinstance(value, Decimal) else Decimal(str(value))
    if not d.is_finite():
        raise BillingValidationError(400, "Monetary values must be finite numbers.")
    return d.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)


def safe_money(value: Decimal | int | float | str | None) -> Decimal:
    if value is None:
        return ZERO
    d = value if isinstance(value, Decimal) else Decimal(str(value))
    if not d.is_finite() or d <= 0:
        return ZERO
    return d


def line_subtotal(item: dict[str, Any]) -> Decimal:
    if item.get("isVoided") or int(item.get("qty", 0)) <= 0:
        return ZERO
    unit = safe_money(item.get("unitPrice"))
    addons = item.get("addOns") or []
    addons_total = sum((safe_money(a.get("price")) for a in addons), Decimal("0"))
    return (unit + addons_total) * Decimal(int(item["qty"]))


@dataclass(frozen=True)
class BillComputation:
    active_items: list[dict[str, Any]]
    voided_item_count: int
    item_count: int
    subtotal: Decimal
    discount_type: str
    requested_discount_value: Decimal
    effective_discount_value: Decimal
    discount_amount: Decimal
    max_allowed_discount_amount: Decimal
    max_allowed_discount_percent: Decimal
    taxable_amount: Decimal
    gst_enabled: bool
    cgst_amount: Decimal
    sgst_amount: Decimal
    total_tax: Decimal
    tax_breakdown_by_rate: dict[str, float]
    grand_total: Decimal
    payment_mode: str
    cash_received: Decimal
    change_due: Decimal
    payment_breakdown: dict[str, float]


def resolve_authoritative_items(
    raw_items: list[dict[str, Any]],
    menu_items_by_id: dict[str, MenuItem],
    *,
    require_available: bool = True,
    allow_custom_items: bool = False,
    reject_price_tamper: bool = True,
) -> list[dict[str, Any]]:
    """Resolve line items exclusively against authoritative DB menu rows."""
    if not raw_items:
        raise BillingValidationError(400, "Order must contain at least one item.")
    if len(raw_items) > 150:
        raise BillingValidationError(400, "Too many line items in a single order.")

    resolved: list[dict[str, Any]] = []
    for entry in raw_items:
        if entry.get("isVoided"):
            continue
        menu_item_id = str(entry.get("menuItemId") or entry.get("menu_item_id") or "").strip()
        try:
            qty = int(entry.get("qty", 0))
        except (TypeError, ValueError) as exc:
            raise BillingValidationError(400, "Item quantity must be an integer.") from exc

        if not menu_item_id or qty <= 0 or qty > 999:
            raise BillingValidationError(
                400, "Each item requires a valid menuItemId and qty between 1 and 999."
            )

        prep_tags = sanitize_prep_tags(entry.get("prepTags") or entry.get("prep_tags"))

        menu_item = menu_items_by_id.get(menu_item_id)
        if menu_item is None:
            if allow_custom_items and menu_item_id.startswith("custom-"):
                name = str(entry.get("name") or "").strip()
                if not name:
                    raise BillingValidationError(400, "Custom item name is required.")
                raw_price = Decimal(str(entry.get("unitPrice", entry.get("unit_price", 0))))
                raw_gst = Decimal(str(entry.get("gstPercent", entry.get("gst_percent", 5))))
                if (
                    not raw_price.is_finite()
                    or raw_price < 0
                    or raw_price > Decimal("1000000")
                    or not raw_gst.is_finite()
                    or raw_gst < 0
                    or raw_gst > 100
                ):
                    raise BillingValidationError(400, "Invalid custom item price or GST.")
                resolved.append(
                    {
                        "menuItemId": menu_item_id,
                        "name": name[:120],
                        "variantName": None,
                        "addOns": [],
                        "qty": qty,
                        "unitPrice": float(round_money(raw_price)),
                        "gstPercent": float(round_money(raw_gst)),
                        "notes": str(entry.get("notes") or "").strip()[:200],
                        "prepTags": prep_tags,
                        "isDone": bool(entry.get("isDone", False)),
                        "readyAt": entry.get("readyAt"),
                        "isServed": bool(entry.get("isServed", False)),
                        "servedAt": entry.get("servedAt"),
                        "isVoided": False,
                        "voidReason": "",
                        "dietaryType": str(entry.get("dietaryType") or "veg"),
                    }
                )
                continue
            raise BillingValidationError(
                400, f'Menu item "{menu_item_id}" does not exist in this restaurant.'
            )

        if require_available and not menu_item.is_available:
            raise BillingValidationError(
                400, f'Menu item "{menu_item.name}" is currently unavailable.'
            )

        variant_req = str(
            entry.get("variantName") or entry.get("variant_name") or ""
        ).strip()
        resolved_variant_name: str | None = None
        authoritative_price = Decimal(str(menu_item.price))

        if variant_req:
            matched_variant = next(
                (
                    v
                    for v in (menu_item.variants or [])
                    if str(v.get("name", "")).strip().lower() == variant_req.lower()
                ),
                None,
            )
            if matched_variant is None:
                raise BillingValidationError(
                    400,
                    f'Unknown variant "{variant_req}" for "{menu_item.name}".',
                )
            resolved_variant_name = str(matched_variant["name"])
            authoritative_price = Decimal(str(matched_variant["price"]))

        resolved_addons: list[dict[str, Any]] = []
        raw_addons = entry.get("addOns") or entry.get("add_ons") or []
        if not isinstance(raw_addons, list):
            raise BillingValidationError(400, "Item addOns must be a list.")
        for raw_addon in raw_addons:
            addon_name = (
                str(raw_addon.get("name", "")).strip()
                if isinstance(raw_addon, dict)
                else str(raw_addon).strip()
            )
            if not addon_name:
                continue
            matched_addon = next(
                (
                    a
                    for a in (menu_item.add_ons or [])
                    if str(a.get("name", "")).strip().lower() == addon_name.lower()
                ),
                None,
            )
            if matched_addon is None:
                raise BillingValidationError(
                    400, f'Unknown add-on "{addon_name}" for "{menu_item.name}".'
                )
            if (
                isinstance(raw_addon, dict)
                and raw_addon.get("price") is not None
                and reject_price_tamper
            ):
                sent_addon_price = Decimal(str(raw_addon["price"]))
                db_addon_price = Decimal(str(matched_addon["price"]))
                if abs(sent_addon_price - db_addon_price) > Decimal("0.01"):
                    raise BillingValidationError(
                        422,
                        f'Add-on price mismatch for "{matched_addon["name"]}".',
                    )
            resolved_addons.append(
                {
                    "name": str(matched_addon["name"]),
                    "price": float(round_money(Decimal(str(matched_addon["price"])))),
                }
            )

        sent_unit_raw = entry.get("unitPrice", entry.get("unit_price"))
        if sent_unit_raw is not None and reject_price_tamper:
            sent_unit = Decimal(str(sent_unit_raw))
            if not sent_unit.is_finite() or abs(sent_unit - authoritative_price) > Decimal("0.01"):
                raise BillingValidationError(
                    422,
                    f'Price mismatch for "{menu_item.name}": '
                    f"client sent {sent_unit}, authoritative price is {authoritative_price}.",
                )

        sent_gst_raw = entry.get("gstPercent", entry.get("gst_percent"))
        authoritative_gst = Decimal(str(menu_item.gst_percent))
        if sent_gst_raw is not None and reject_price_tamper:
            sent_gst = Decimal(str(sent_gst_raw))
            if not sent_gst.is_finite() or abs(sent_gst - authoritative_gst) > Decimal("0.01"):
                raise BillingValidationError(
                    422,
                    f'GST slab mismatch for "{menu_item.name}": '
                    f"client sent {sent_gst}%, authoritative slab is {authoritative_gst}%.",
                )

        notes = str(entry.get("notes") or "").strip()[:200]
        resolved.append(
            {
                "menuItemId": str(menu_item.id),
                "name": menu_item.name,
                "variantName": resolved_variant_name,
                "addOns": resolved_addons,
                "qty": qty,
                "unitPrice": float(round_money(authoritative_price)),
                "gstPercent": float(round_money(authoritative_gst)),
                "notes": notes,
                "prepTags": prep_tags,
                "isDone": bool(entry.get("isDone", False)),
                "readyAt": entry.get("readyAt"),
                "isServed": bool(entry.get("isServed", False)),
                "servedAt": entry.get("servedAt"),
                "isVoided": False,
                "voidReason": "",
                "dietaryType": menu_item.dietary_type,
            }
        )

    if not resolved:
        raise BillingValidationError(400, "At least one non-voided item is required.")
    return resolved


def compute_bill(
    *,
    items: list[dict[str, Any]],
    gst_enabled: bool = True,
    discount_type: str = "none",
    discount_value: Decimal | float | int = Decimal("0.00"),
    can_apply_discount: bool = True,
    max_discount_percent: Decimal | float | int = Decimal("100.00"),
    payment_mode: str = "cash",
    cash_received: Decimal | float | int = Decimal("0.00"),
    split_cash: Decimal | float | int = Decimal("0.00"),
    split_upi: Decimal | float | int = Decimal("0.00"),
    split_card: Decimal | float | int = Decimal("0.00"),
    reject_unauthorized_discount: bool = True,
) -> BillComputation:
    if discount_type not in ALLOWED_DISCOUNT_TYPES:
        raise BillingValidationError(400, f"Invalid discount_type: {discount_type}")
    if payment_mode not in ALLOWED_PAYMENT_MODES:
        raise BillingValidationError(400, f"Invalid payment_mode: {payment_mode}")

    active_items = [
        i for i in items if not i.get("isVoided") and int(i.get("qty", 0)) > 0
    ]
    if not active_items:
        raise BillingValidationError(400, "A bill must contain at least one active item.")
    voided_count = sum(1 for i in items if i.get("isVoided"))
    item_count = sum(int(i["qty"]) for i in active_items)

    raw_subtotal = sum((line_subtotal(i) for i in active_items), Decimal("0"))
    subtotal = round_money(max(ZERO, raw_subtotal))

    max_pct_dec = Decimal(str(max_discount_percent))
    if not max_pct_dec.is_finite():
        max_pct_dec = Decimal("0")
    safe_max_pct = (
        min(Decimal("100"), max(Decimal("0"), max_pct_dec))
        if can_apply_discount
        else Decimal("0")
    )
    max_allowed_flat = round_money(subtotal * (safe_max_pct / HUNDRED))

    req_disc = Decimal(str(discount_value))
    if not req_disc.is_finite() or req_disc < 0:
        raise BillingValidationError(400, "Discount value must be non-negative and finite.")

    effective_discount_value = ZERO
    discount_amount = ZERO

    if discount_type != "none" and req_disc > 0:
        if not can_apply_discount:
            if reject_unauthorized_discount:
                raise BillingValidationError(
                    403, "Your role does not have permission to apply discounts."
                )
        elif discount_type == "flatInr":
            if req_disc > max_allowed_flat + Decimal("0.0001"):
                if reject_unauthorized_discount:
                    raise BillingValidationError(
                        403,
                        "Discount exceeds maximum allowed limit "
                        f"({safe_max_pct:.0f}% / {max_allowed_flat}).",
                    )
                effective_discount_value = max_allowed_flat
            else:
                effective_discount_value = round_money(req_disc)
            discount_amount = min(effective_discount_value, subtotal)
        elif discount_type == "percent":
            if req_disc > safe_max_pct + Decimal("0.0001"):
                if reject_unauthorized_discount:
                    raise BillingValidationError(
                        403,
                        f"Discount exceeds maximum allowed limit ({safe_max_pct:.0f}%).",
                    )
                effective_discount_value = safe_max_pct
            else:
                effective_discount_value = round_money(req_disc)
            discount_amount = min(
                round_money(subtotal * (effective_discount_value / HUNDRED)),
                subtotal,
            )

    taxable_amount = round_money(max(ZERO, subtotal - discount_amount))

    cgst_amount = ZERO
    sgst_amount = ZERO
    total_tax = ZERO
    tax_breakdown_by_rate: dict[str, float] = {}

    if gst_enabled and taxable_amount > ZERO and subtotal > ZERO:
        discount_ratio = taxable_amount / subtotal
        raw_buckets: dict[Decimal, Decimal] = {}
        raw_total_tax = Decimal("0")

        for item in active_items:
            rate = Decimal(str(item.get("gstPercent", 5)))
            rate = min(Decimal("100"), max(Decimal("0"), rate))
            item_taxable = line_subtotal(item) * discount_ratio
            item_tax = item_taxable * (rate / HUNDRED)
            raw_total_tax += item_tax
            if rate > 0:
                raw_buckets[rate] = raw_buckets.get(rate, Decimal("0")) + item_tax

        rounded_tax_total = round_money(max(ZERO, raw_total_tax))
        cgst_amount = round_money(rounded_tax_total / Decimal("2"))
        sgst_amount = round_money(rounded_tax_total - cgst_amount)
        total_tax = round_money(cgst_amount + sgst_amount)
        for rate_key in sorted(raw_buckets):
            tax_breakdown_by_rate[str(float(rate_key))] = float(
                round_money(raw_buckets[rate_key])
            )

    grand_total = round_money(max(ZERO, taxable_amount + total_tax))

    cash_dec = Decimal(str(cash_received))
    if not cash_dec.is_finite() or cash_dec < 0:
        raise BillingValidationError(400, "Cash received cannot be negative.")
    safe_cash = round_money(cash_dec) if cash_dec > 0 else ZERO

    change_due = ZERO
    payment_breakdown: dict[str, float]

    if payment_mode == "cash":
        payment_breakdown = {"cash": float(grand_total)}
        if safe_cash > 0:
            if safe_cash < grand_total:
                shortfall = round_money(grand_total - safe_cash)
                raise BillingValidationError(
                    400, f"Cash received is short by {shortfall}."
                )
            change_due = round_money(safe_cash - grand_total)
        else:
            safe_cash = grand_total
    elif payment_mode == "upi":
        payment_breakdown = {"upi": float(grand_total)}
        safe_cash = ZERO
    elif payment_mode == "card":
        payment_breakdown = {"card": float(grand_total)}
        safe_cash = ZERO
    else:  # split
        c_raw = Decimal(str(split_cash))
        u_raw = Decimal(str(split_upi))
        k_raw = Decimal(str(split_card))
        if (
            not c_raw.is_finite()
            or not u_raw.is_finite()
            or not k_raw.is_finite()
            or c_raw < 0
            or u_raw < 0
            or k_raw < 0
        ):
            raise BillingValidationError(400, "Split payment amounts cannot be negative.")
        c = round_money(c_raw)
        u = round_money(u_raw)
        k = round_money(k_raw)
        split_sum = round_money(c + u + k)
        diff = abs(grand_total - split_sum)
        if diff > SPLIT_TOLERANCE:
            raise BillingValidationError(
                400,
                f"Split payment sum ({split_sum}) must match grand total ({grand_total}).",
            )
        payment_breakdown = {"cash": float(c), "upi": float(u), "card": float(k)}
        safe_cash = c

    return BillComputation(
        active_items=active_items,
        voided_item_count=voided_count,
        item_count=item_count,
        subtotal=subtotal,
        discount_type=discount_type if discount_amount > 0 else "none",
        requested_discount_value=req_disc,
        effective_discount_value=effective_discount_value if discount_amount > 0 else ZERO,
        discount_amount=discount_amount,
        max_allowed_discount_amount=max_allowed_flat,
        max_allowed_discount_percent=safe_max_pct,
        taxable_amount=taxable_amount,
        gst_enabled=gst_enabled,
        cgst_amount=cgst_amount,
        sgst_amount=sgst_amount,
        total_tax=total_tax,
        tax_breakdown_by_rate=tax_breakdown_by_rate,
        grand_total=grand_total,
        payment_mode=payment_mode,
        cash_received=safe_cash,
        change_due=change_due,
        payment_breakdown=payment_breakdown,
    )
