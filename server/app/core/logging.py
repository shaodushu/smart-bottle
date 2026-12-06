from __future__ import annotations

import logging
import re

_TOKEN_QUERY = re.compile(r"(token=)[^&\s]+", re.IGNORECASE)

configured = False


def redact(value: str) -> str:
    return _TOKEN_QUERY.sub(r"\1<redacted>", value)


class TokenRedactionFilter(logging.Filter):
    def filter(self, record: logging.LogRecord) -> bool:
        # uvicorn.access uses a structured args tuple consumed by its formatter;
        # leave those records untouched and rely on --no-access-log in Docker.
        if record.args:
            return True
        if isinstance(record.msg, str):
            record.msg = redact(record.msg)
        return True


def configure_logging(level: str = "INFO") -> None:
    global configured
    if configured:
        return
    logging.basicConfig(
        level=level.upper(),
        format="%(asctime)s %(levelname)s %(name)s %(message)s",
    )
    for name in ("uvicorn.access", "uvicorn.error"):
        logging.getLogger(name).addFilter(TokenRedactionFilter())
    configured = True
