# Legacy Firebase Guest Web Bundle (Superseded)

This directory (`customer_web/`) was the legacy Firebase Hosting / Firestore guest menu bundle.
It is **superseded by [`../web_guest/`](../web_guest/)** which talks directly to the FastAPI + PostgreSQL backend and supports both same-origin serving (`/r/{slug}/t/{code}`) and custom per-restaurant Cloudflare Pages deployments (`/?r={slug}&t={code}&sig={sig}`).

No Flutter code or backend tests depend on `customer_web/`. Retained only for historical `firebase.json` reference.
