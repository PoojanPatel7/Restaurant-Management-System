from __future__ import annotations

import asyncio
import logging
import smtplib
from email.message import EmailMessage

import httpx

from app.config import Settings

logger = logging.getLogger(__name__)


class EmailSender:
    """Transactional email dispatcher supporting Resend API or SMTP with safe local fallback."""

    async def send_email(
        self,
        *,
        to_email: str,
        subject: str,
        text_body: str,
        html_body: str | None = None,
        settings: Settings,
    ) -> bool:
        resend_key = settings.resend_api_key.strip()
        if resend_key:
            payload: dict[str, object] = {
                "from": settings.email_from.strip() or "Dawatos <noreply@dawatos.in>",
                "to": [to_email],
                "subject": subject,
                "text": text_body,
            }
            if html_body:
                payload["html"] = html_body
            try:
                async with httpx.AsyncClient(timeout=10.0) as client:
                    resp = await client.post(
                        "https://api.resend.com/emails",
                        headers={
                            "Authorization": f"Bearer {resend_key}",
                            "Content-Type": "application/json",
                        },
                        json=payload,
                    )
                    if 200 <= resp.status_code < 300:
                        return True
                    logger.warning("Resend email delivery failed with HTTP %s", resp.status_code)
                    return False
            except Exception as exc:
                logger.warning("Resend email delivery error: %s", exc)
                return False

        smtp_host = settings.smtp_host.strip()
        if smtp_host:
            msg = EmailMessage()
            msg["Subject"] = subject
            msg["From"] = settings.email_from.strip() or "noreply@dawatos.in"
            msg["To"] = to_email
            msg.set_content(text_body)
            if html_body:
                msg.add_alternative(html_body, subtype="html")
            try:
                await asyncio.to_thread(self._send_smtp_sync, msg, settings)
                return True
            except Exception as exc:
                logger.warning("SMTP email delivery error: %s", exc)
                return False

        if settings.environment.lower() in {"production", "staging"}:
            logger.warning(
                "EmailSender is unconfigured (set RESEND_API_KEY or SMTP_HOST); "
                "cannot deliver transactional email."
            )
        else:
            logger.info(
                "EmailSender unconfigured (non-production mode); skipped email '%s' to %s",
                subject,
                to_email,
            )
        return False

    @staticmethod
    def _send_smtp_sync(msg: EmailMessage, settings: Settings) -> None:
        host = settings.smtp_host.strip()
        port = int(settings.smtp_port)
        with smtplib.SMTP(host, port, timeout=10.0) as server:
            if settings.smtp_use_tls:
                server.starttls()
            user = settings.smtp_user.strip()
            password = settings.smtp_password
            if user:
                server.login(user, password)
            server.send_message(msg)

    async def send_password_reset_otp(
        self,
        *,
        to_email: str,
        otp: str,
        restaurant_name: str,
        settings: Settings,
    ) -> bool:
        subject = "Dawatos Password Reset Code"
        text_body = (
            f"Hello,\n\n"
            f"Your Dawatos owner password reset code for {restaurant_name} is: {otp}\n\n"
            f"This code expires in 15 minutes. If you did not request a password reset, "
            f"you can safely ignore this email.\n"
        )
        html_body = (
            "<div style=\"font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif;"
            'max-width:480px;margin:0 auto;padding:24px;color:#1D1D1F;">'
            "<h2 style=\"margin:0 0 12px;\">Dawatos Password Reset</h2>"
            f"<p>Use this 6-digit verification code to reset the owner password for "
            f"<strong>{restaurant_name}</strong>:</p>"
            f"<p style=\"font-size:28px;font-weight:700;letter-spacing:6px;"
            f"font-family:ui-monospace,monospace;background:#F2F2F7;padding:14px 18px;"
            f'border-radius:12px;text-align:center;">{otp}</p>'
            "<p style=\"color:#6E6E73;font-size:13px;\">This code expires in 15 minutes.</p>"
            "</div>"
        )
        return await self.send_email(
            to_email=to_email,
            subject=subject,
            text_body=text_body,
            html_body=html_body,
            settings=settings,
        )


email_sender = EmailSender()
