from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException


class ApiError(Exception):
    """An error the apps can show to the user.

    The body is FastAPI's usual {"detail": "..."} (the Flutter apps show the
    detail text), plus a stable machine-readable "code".
    """

    def __init__(self, status: int, code: str, message: str):
        self.status = status
        self.code = code
        self.message = message


def not_found(what: str = "Record") -> ApiError:
    return ApiError(404, "NOT_FOUND", f"{what} not found.")


def forbidden(message: str = "You are not allowed to do this.") -> ApiError:
    return ApiError(403, "FORBIDDEN", message)


def install_error_handlers(app: FastAPI) -> None:
    @app.exception_handler(ApiError)
    async def _api_error(_: Request, exc: ApiError):
        return JSONResponse(status_code=exc.status, content={"detail": exc.message, "code": exc.code})

    @app.exception_handler(RequestValidationError)
    async def _validation(_: Request, exc: RequestValidationError):
        errors = exc.errors()
        first = errors[0] if errors else {}
        field = ".".join(str(p) for p in first.get("loc", []) if p not in ("body", "query", "path"))
        message = first.get("msg", "Invalid request.")
        detail = f"{field}: {message}" if field else message
        return JSONResponse(
            status_code=422,
            content={
                "detail": detail,
                "code": "VALIDATION_ERROR",
                "errors": [{"field": ".".join(map(str, e.get("loc", []))), "message": e.get("msg")} for e in errors],
            },
        )

    @app.exception_handler(StarletteHTTPException)
    async def _http(_: Request, exc: StarletteHTTPException):
        code = {401: "UNAUTHORIZED", 403: "FORBIDDEN", 404: "NOT_FOUND", 405: "METHOD_NOT_ALLOWED"}.get(exc.status_code, "HTTP_ERROR")
        return JSONResponse(status_code=exc.status_code, content={"detail": str(exc.detail), "code": code}, headers=exc.headers)
