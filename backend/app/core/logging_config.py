import logging
import re

_SENSITIVE_PATTERNS = [
    re.compile(r"(AIza[0-9A-Za-z\-_]{20,})"),
    re.compile(r"(AQ\.[0-9A-Za-z\-_\.]{15,})"),
    re.compile(r"(Bearer\s+[0-9A-Za-z\-_\.=]+)", re.IGNORECASE),
    re.compile(r"([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})"),
]


def scrub_text(value: str) -> str:
    cleaned = value
    for pat in _SENSITIVE_PATTERNS:
        cleaned = pat.sub("[REDACTED]", cleaned)
    return cleaned


class PrivacyScrubFilter(logging.Filter):
    """Ensures logs never emit API keys, tokens, emails, or sensitive payloads."""

    def filter(self, record: logging.LogRecord) -> bool:
        if isinstance(record.msg, str):
            record.msg = scrub_text(record.msg)
        if record.args:
            if isinstance(record.args, tuple):
                record.args = tuple(scrub_text(str(a)) if isinstance(a, str) else a for a in record.args)
            elif isinstance(record.args, dict):
                record.args = {
                    k: scrub_text(str(v)) if isinstance(v, str) else v
                    for k, v in record.args.items()
                }
        return True


def configure_logging(level_name: str = "INFO") -> None:
    level = getattr(logging, level_name.upper(), logging.INFO)
    logging.basicConfig(
        level=level,
        format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
    )
    scrub_filter = PrivacyScrubFilter()
    root_logger = logging.getLogger()
    root_logger.addFilter(scrub_filter)
    for handler in root_logger.handlers:
        handler.addFilter(scrub_filter)
    # Prevent httpx from logging full URLs with API keys in query params
    logging.getLogger("httpx").setLevel(logging.WARNING)
    logging.getLogger("httpcore").setLevel(logging.WARNING)
