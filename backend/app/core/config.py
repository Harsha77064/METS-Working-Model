from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """All settings can be overridden with environment variables or a .env file."""

    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    database_url: str = "postgresql+psycopg://postgres:postgres@localhost:5432/mets"
    secret_key: str = "dev-only-secret-change-me-in-production-0123456789"
    timezone: str = "Asia/Kolkata"

    access_token_minutes: int = 12 * 60
    refresh_token_days: int = 30
    login_challenge_minutes: int = 5
    file_url_minutes: int = 60

    upload_dir: str = "uploads"
    max_upload_mb: int = 8
    max_visit_photos: int = 5

    # GPS rules: a reading must be this fresh and this accurate.
    gps_max_age_seconds: int = 120
    gps_max_accuracy_m: float = 100
    # A visit whose GPS reading is older than this when submitted gets flagged.
    visit_location_max_age_minutes: int = 30
    # Live map markers older than this are reported as stale.
    live_stale_minutes: int = 15

    cors_origins: list[str] = ["http://localhost:5173"]
    cors_origin_regex: str = r"https?://(localhost|127\.0\.0\.1)(:\d+)?"

    # false = password-only sign-in and GPS-only check-in, with no selfies.
    face_check_enabled: bool = True
    face_provider: str = "stub"


settings = Settings()
