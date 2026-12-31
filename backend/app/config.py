from __future__ import annotations

from functools import lru_cache
from typing import Literal

from pydantic import Field, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    environment: str = "development"
    app_name: str = "PlateGrid Cloud API"
    api_prefix: str = "/api/v1"
    public_order_base_url: str = "https://order.plategrid.in"

    database_url: str = (
        "postgresql+asyncpg://plategrid_app:plategrid_app_dev_secret@localhost:5432/plategrid"
    )
    migration_database_url: str | None = None
    app_db_password: str = "plategrid_app_dev_secret"
    db_pooler_mode: Literal["direct", "transaction"] = "direct"
    db_pool_size: int = Field(default=10, ge=1, le=50)
    db_max_overflow: int = Field(default=10, ge=0, le=50)
    redis_url: str | None = None

    jwt_secret_key: str = "dev-jwt-secret-key-must-be-at-least-32-bytes-long"
    guest_cookie_secret: str = "dev-guest-cookie-secret-must-be-at-least-32-bytes"
    table_pin_pepper: str = "dev-table-pin-pepper-must-be-at-least-32-bytes-long"
    pin_encryption_key: str = "dev-pin-encryption-key-must-be-at-least-32-bytes"

    access_token_minutes: int = 15
    refresh_token_days: int = 7
    guest_cookie_hours: int = 12
    cookie_secure: bool = True
    cors_allowed_origins: str = "https://app.plategrid.in,https://order.plategrid.in"

    turnstile_secret_key: str = ""

    resend_api_key: str = ""
    smtp_host: str = ""
    smtp_port: int = 587
    smtp_user: str = ""
    smtp_password: str = ""
    smtp_use_tls: bool = True
    email_from: str = "Dawatos <noreply@dawatos.in>"

    argon2_time_cost: int = 2
    argon2_memory_cost: int = 65536
    argon2_parallelism: int = 2

    sync_event_retention_days: int = 7
    join_rate_limit_max_failures: int = 5
    join_rate_limit_window_seconds: int = 600
    session_pin_max_failures: int = 8
    staff_auth_max_failures: int = 5
    staff_auth_window_seconds: int = 300

    # Optional super-admin provisioning secret for tenant creation endpoint
    super_admin_api_key: str = ""
    platform_admin_api_key: str = ""

    @field_validator(
        "jwt_secret_key",
        "guest_cookie_secret",
        "table_pin_pepper",
        "pin_encryption_key",
    )
    @classmethod
    def _validate_secret_len(cls, v: str) -> str:
        if len(v.strip()) < 32:
            raise ValueError("Cryptographic secrets must be at least 32 characters.")
        return v.strip()

    @property
    def effective_migration_url(self) -> str:
        return self.migration_database_url or self.database_url

    @property
    def cors_origins_list(self) -> list[str]:
        return [o.strip() for o in self.cors_allowed_origins.split(",") if o.strip()]

    def validate_production_safety(self) -> None:
        if self.environment.lower() in {"production", "staging"}:
            secrets = [
                self.jwt_secret_key,
                self.guest_cookie_secret,
                self.table_pin_pepper,
                self.pin_encryption_key,
            ]
            for sec in secrets:
                if sec.startswith("dev-") or "replace-with" in sec:
                    raise RuntimeError(
                        "Production environment cannot boot with placeholder cryptographic secrets."
                    )


@lru_cache(maxsize=1)
def get_settings() -> Settings:
    return Settings()
