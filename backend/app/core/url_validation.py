from __future__ import annotations

import ipaddress
from urllib.parse import urlsplit

_BLOCKED_HOSTNAMES = frozenset(
    {
        "localhost",
        "localhost.localdomain",
        "ip6-localhost",
        "ip6-loopback",
        "metadata.google.internal",
    }
)
_BLOCKED_SUFFIXES = (".localhost", ".local", ".internal", ".home.arpa", ".lan")


def extract_origin(url: str) -> str:
    """Return canonical `scheme://host[:port]` origin for a validated URL."""
    parsed = urlsplit(url.strip())
    scheme = parsed.scheme.lower()
    host = (parsed.hostname or "").lower()
    host_fmt = f"[{host}]" if ":" in host else host
    port = parsed.port
    default_port = 443 if scheme == "https" else (80 if scheme == "http" else None)
    port_suffix = f":{port}" if port is not None and port != default_port else ""
    return f"{scheme}://{host_fmt}{port_suffix}"


def validate_custom_menu_url(raw_url: str) -> tuple[str, str]:
    """Validate a custom Cloudflare Pages menu URL and return `(normalized_url, origin)`.

    Enforces HTTPS, public hostname (blocking localhost, private/loopback/link-local IPs,
    and dangerous schemes like `javascript:` / `data:` / `file:`), no userinfo, and no
    query string or fragment.
    """
    cleaned = raw_url.strip()
    if not cleaned:
        raise ValueError("Custom menu URL cannot be empty.")
    if any(ch.isspace() or ord(ch) < 32 for ch in cleaned):
        raise ValueError("Custom menu URL must not contain whitespace or control characters.")

    parsed = urlsplit(cleaned)
    if parsed.scheme.lower() != "https":
        raise ValueError("Custom menu URL must use https://.")
    if parsed.username or parsed.password:
        raise ValueError("Custom menu URL must not include credentials.")
    if parsed.query or parsed.fragment:
        raise ValueError("Custom menu URL must not include query parameters or fragments.")

    host = (parsed.hostname or "").strip().lower().rstrip(".")
    if not host:
        raise ValueError("Custom menu URL must include a valid public hostname.")
    if host in _BLOCKED_HOSTNAMES or host.endswith(_BLOCKED_SUFFIXES):
        raise ValueError("Private or localhost menu URLs are not allowed.")

    try:
        ip_obj = ipaddress.ip_address(host)
    except ValueError:
        ip_obj = None

    if ip_obj is not None:
        if (
            ip_obj.is_private
            or ip_obj.is_loopback
            or ip_obj.is_link_local
            or ip_obj.is_multicast
            or ip_obj.is_reserved
            or ip_obj.is_unspecified
            or not ip_obj.is_global
        ):
            raise ValueError("Private or non-routable IP addresses are not allowed.")
        raise ValueError("Custom menu URL must use a public HTTPS domain name.")

    if "." not in host or ".." in host:
        raise ValueError("Custom menu URL must use a valid public domain name.")

    try:
        port = parsed.port
    except ValueError as exc:
        raise ValueError("Custom menu URL contains an invalid port.") from exc
    if port is not None and not (1 <= port <= 65535):
        raise ValueError("Custom menu URL port must be between 1 and 65535.")

    port_suffix = f":{port}" if port is not None and port != 443 else ""
    origin = f"https://{host}{port_suffix}"
    path = parsed.path.rstrip("/")
    normalized_url = f"{origin}{path}"
    return normalized_url, origin
