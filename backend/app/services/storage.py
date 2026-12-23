"""Photo storage on local disk, served through short-lived signed links.

To move to S3 later, change save_image() and the /files route only.
"""

import hashlib
import hmac
import time
import uuid
from pathlib import Path

from fastapi import Request, UploadFile

from app.core.config import settings
from app.core.errors import ApiError

ALLOWED_TYPES = {"image/jpeg": ".jpg", "image/png": ".png", "image/webp": ".webp"}
_MAGIC = {b"\xff\xd8\xff": ".jpg", b"\x89PNG\r\n\x1a\n": ".png", b"RIFF": ".webp"}


def upload_root() -> Path:
    root = Path(settings.upload_dir).resolve()
    root.mkdir(parents=True, exist_ok=True)
    return root


def _detect_extension(data: bytes) -> str | None:
    for magic, ext in _MAGIC.items():
        if data.startswith(magic):
            if ext == ".webp" and data[8:12] != b"WEBP":
                continue
            return ext
    return None


def read_image(file: UploadFile) -> tuple[bytes, str]:
    """Read and check an uploaded photo. Returns (bytes, extension)."""
    limit = settings.max_upload_mb * 1024 * 1024
    data = file.file.read(limit + 1)
    if len(data) > limit:
        raise ApiError(413, "FILE_TOO_LARGE", f"Each photo must be under {settings.max_upload_mb} MB.")
    if not data:
        raise ApiError(422, "FILE_EMPTY", "A photo was empty.")
    ext = _detect_extension(data)
    if ext is None:
        raise ApiError(422, "FILE_TYPE", "Photos must be JPEG, PNG or WebP images.")
    return data, ext


def save_image(data: bytes, ext: str, folder: str) -> str:
    """Save bytes under uploads/<folder>/ and return the relative path."""
    directory = upload_root() / folder
    directory.mkdir(parents=True, exist_ok=True)
    name = f"{uuid.uuid4().hex}{ext}"
    (directory / name).write_bytes(data)
    return f"{folder}/{name}"


def absolute_path(relative: str) -> Path:
    root = upload_root()
    path = (root / relative).resolve()
    if root not in path.parents:
        raise ApiError(404, "NOT_FOUND", "File not found.")
    return path


def delete_file(relative: str) -> None:
    try:
        absolute_path(relative).unlink(missing_ok=True)
    except ApiError:
        pass


def _signature(kind: str, obj_id: int, expires: int) -> str:
    msg = f"{kind}:{obj_id}:{expires}".encode()
    return hmac.new(settings.secret_key.encode(), msg, hashlib.sha256).hexdigest()[:32]


def signed_url(request: Request, kind: str, obj_id: int) -> str:
    expires = int(time.time()) + settings.file_url_minutes * 60
    url = request.url_for("get_file", kind=kind, obj_id=str(obj_id))
    return f"{url}?exp={expires}&sig={_signature(kind, obj_id, expires)}"


def check_signature(kind: str, obj_id: int, expires: int, sig: str) -> None:
    if expires < time.time():
        raise ApiError(403, "LINK_EXPIRED", "This photo link has expired. Reload to get a new one.")
    if not hmac.compare_digest(_signature(kind, obj_id, expires), sig):
        raise ApiError(403, "LINK_INVALID", "This photo link is not valid.")


def photo_id_from_url(url: str) -> int | None:
    """Pull the photo ID out of a signed link the app sends back in keep_photos."""
    path = url.split("?", 1)[0].rstrip("/")
    parts = path.split("/")
    if len(parts) >= 2 and parts[-2] == "visit-photo" and parts[-1].isdigit():
        return int(parts[-1])
    return None
