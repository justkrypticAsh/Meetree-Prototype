import hashlib
import hmac
import os
import secrets
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Dict, List, Optional, Tuple

from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from fastapi import Header, HTTPException, status

from backend.app.core.config import settings
from backend.app.core.database import get_db_connection

# Per-device in-memory sliding window rate limit: {key: [timestamps]}
_rate_buckets: Dict[str, List[float]] = {}


def _derive_aes_key() -> bytes:
    return hashlib.sha256(settings.SERVER_AT_REST_SECRET.encode("utf-8")).digest()


def encrypt_ephemeral_bytes(plaintext: bytes) -> bytes:
    """Encrypts temporary payloads/audio at rest on server with AES-256-GCM."""
    aesgcm = AESGCM(_derive_aes_key())
    nonce = os.urandom(12)
    ciphertext = aesgcm.encrypt(nonce, plaintext, None)
    return nonce + ciphertext


def decrypt_ephemeral_bytes(blob: bytes) -> bytes:
    if len(blob) < 13:
        raise ValueError("Corrupted encrypted blob.")
    aesgcm = AESGCM(_derive_aes_key())
    nonce = blob[:12]
    ciphertext = blob[12:]
    return aesgcm.decrypt(nonce, ciphertext, None)


def secure_delete_file(path_str: Optional[str]) -> None:
    if not path_str:
        return
    try:
        p = Path(path_str)
        if p.exists() and p.is_file():
            # Overwrite with zeros before unlink for ephemeral audio hygiene
            size = p.stat().st_size
            if size > 0 and size < 64 * 1024 * 1024:
                with open(p, "wb") as f:
                    f.write(b"\x00" * size)
            p.unlink(missing_ok=True)
    except Exception:
        pass


def sign_device_token(device_id: str, nonce: str) -> str:
    payload = f"{device_id}.{nonce}"
    sig = hmac.new(
        settings.DEVICE_AUTH_SECRET.encode("utf-8"),
        payload.encode("utf-8"),
        hashlib.sha256,
    ).hexdigest()
    return f"{payload}.{sig}"


def hash_token(token: str) -> str:
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


def register_or_rotate_device(device_id: Optional[str] = None, attestation_mode: str = "keychain_hmac") -> Tuple[str, str]:
    dev_id = device_id.strip() if device_id and device_id.strip() else f"dev_{secrets.token_hex(12)}"
    nonce = secrets.token_urlsafe(24)
    token = sign_device_token(dev_id, nonce)
    token_digest = hash_token(token)
    now = datetime.now(timezone.utc)
    today = now.strftime("%Y-%m-%d")

    conn = get_db_connection()
    cursor = conn.cursor()
    cursor.execute(
        """
        INSERT INTO devices (device_id, token_hash, attestation_mode, daily_count, quota_date, created_at)
        VALUES (?, ?, ?, 0, ?, ?)
        ON CONFLICT(device_id) DO UPDATE SET
            token_hash = excluded.token_hash,
            attestation_mode = excluded.attestation_mode
        """,
        (dev_id, token_digest, attestation_mode, today, now.isoformat()),
    )
    conn.commit()
    conn.close()
    return dev_id, token


def check_rate_limit(bucket_key: str, max_requests: Optional[int] = None, window_seconds: int = 60) -> None:
    limit = max_requests or settings.RATE_LIMIT_PER_MIN
    now = time.time()
    hits = [t for t in _rate_buckets.get(bucket_key, []) if now - t < window_seconds]
    if len(hits) >= limit:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail="Rate limit exceeded. Retry with backoff.",
        )
    hits.append(now)
    _rate_buckets[bucket_key] = hits


def verify_device_headers(
    x_device_id: Optional[str] = Header(default=None),
    x_device_token: Optional[str] = Header(default=None),
) -> str:
    if not x_device_id or not x_device_token:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing device authentication headers.",
        )

    parts = x_device_token.split(".")
    if len(parts) != 3 or parts[0] != x_device_id:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid device token format.",
        )

    expected = sign_device_token(parts[0], parts[1])
    if not hmac.compare_digest(expected, x_device_token):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Device signature mismatch.",
        )

    conn = get_db_connection()
    cursor = conn.cursor()
    cursor.execute("SELECT token_hash FROM devices WHERE device_id = ?", (x_device_id,))
    row = cursor.fetchone()
    conn.close()

    if not row or not hmac.compare_digest(row["token_hash"], hash_token(x_device_token)):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Unregistered or revoked device.",
        )

    check_rate_limit(f"dev_{x_device_id}")
    return x_device_id


def consume_daily_quota(device_id: str) -> None:
    today = datetime.now(timezone.utc).strftime("%Y-%m-%d")
    conn = get_db_connection()
    cursor = conn.cursor()
    cursor.execute("SELECT daily_count, quota_date FROM devices WHERE device_id = ?", (device_id,))
    row = cursor.fetchone()
    if not row:
        conn.close()
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Device not found.")

    count = row["daily_count"] if row["quota_date"] == today else 0
    if count >= settings.DAILY_JOB_QUOTA:
        conn.close()
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail="Daily device job quota reached.",
        )

    cursor.execute(
        "UPDATE devices SET daily_count = ?, quota_date = ? WHERE device_id = ?",
        (count + 1, today, device_id),
    )
    conn.commit()
    conn.close()
