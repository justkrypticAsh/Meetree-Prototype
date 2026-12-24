import sqlite3
from backend.app.core.config import settings


def get_db_connection() -> sqlite3.Connection:
    conn = sqlite3.connect(settings.DATABASE_PATH, timeout=15.0)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA journal_mode=WAL")
    conn.execute("PRAGMA synchronous=NORMAL")
    conn.execute("PRAGMA busy_timeout=10000")
    conn.execute("PRAGMA foreign_keys=ON")
    return conn


def init_db() -> None:
    """
    Initializes stateless operational tables only.
    The server stores NO permanent meeting history, transcripts, MoMs, or groups.
    """
    conn = get_db_connection()
    cursor = conn.cursor()

    cursor.executescript(
        """
        CREATE TABLE IF NOT EXISTS devices (
            device_id TEXT PRIMARY KEY,
            token_hash TEXT NOT NULL,
            attestation_mode TEXT NOT NULL DEFAULT 'keychain_hmac',
            daily_count INTEGER NOT NULL DEFAULT 0,
            quota_date TEXT NOT NULL,
            push_token TEXT,
            created_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS jobs (
            job_id TEXT PRIMARY KEY,
            device_id TEXT NOT NULL,
            idempotency_key TEXT,
            status TEXT NOT NULL,
            stage_message TEXT NOT NULL DEFAULT '',
            transcription_engine TEXT NOT NULL DEFAULT 'gemini',
            model_name TEXT NOT NULL DEFAULT '',
            input_audio_path TEXT,
            input_payload_enc BLOB,
            result_json_enc BLOB,
            metrics_json TEXT,
            error_code TEXT,
            error_message TEXT,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            expires_at TEXT NOT NULL
        );

        CREATE UNIQUE INDEX IF NOT EXISTS idx_jobs_device_idem
            ON jobs(device_id, idempotency_key)
            WHERE idempotency_key IS NOT NULL;

        CREATE INDEX IF NOT EXISTS idx_jobs_expires
            ON jobs(expires_at);

        CREATE TABLE IF NOT EXISTS usage_logs (
            id TEXT PRIMARY KEY,
            job_id TEXT NOT NULL,
            device_id TEXT NOT NULL,
            stage TEXT NOT NULL,
            model_name TEXT NOT NULL,
            input_tokens INTEGER NOT NULL DEFAULT 0,
            output_tokens INTEGER NOT NULL DEFAULT 0,
            latency_ms INTEGER NOT NULL DEFAULT 0,
            estimated_cost_usd REAL NOT NULL DEFAULT 0.0,
            status TEXT NOT NULL,
            created_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS share_blobs (
            token TEXT PRIMARY KEY,
            device_id TEXT NOT NULL,
            ciphertext_b64 TEXT NOT NULL,
            nonce_b64 TEXT NOT NULL,
            as_of TEXT NOT NULL,
            created_at TEXT NOT NULL,
            expires_at TEXT NOT NULL
        );

        CREATE INDEX IF NOT EXISTS idx_shares_expires
            ON share_blobs(expires_at);
        """
    )

    conn.commit()
    conn.close()
