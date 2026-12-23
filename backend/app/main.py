import logging

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.core.config import settings
from app.core.errors import install_error_handlers
from app.api.v1 import admin, auth, field, team_lead

API_PREFIX = "/api/v1"

app = FastAPI(
    title="METS API",
    version="0.1.0",
    description=(
        "Backend for the Marketing Executive Tracking System: the Executive app, "
        "the Team Lead app and the Admin dashboard."
    ),
    docs_url=f"{API_PREFIX}/docs",
    openapi_url=f"{API_PREFIX}/openapi.json",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins,
    allow_origin_regex=settings.cors_origin_regex,
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)
install_error_handlers(app)

for r in (auth.router, field.router, team_lead.router, admin.router):
    app.include_router(r, prefix=API_PREFIX)


@app.get(f"{API_PREFIX}/health", tags=["health"])
def health():
    return {"ok": True}


if settings.secret_key.startswith("dev-only"):
    logging.getLogger("uvicorn.error").warning("SECRET_KEY is the development default. Set it in .env before deploying.")
