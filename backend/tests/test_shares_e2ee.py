import base64
import json
import os
from datetime import datetime, timedelta, timezone

from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from fastapi.testclient import TestClient

from backend.app.main import app
from backend.app.services.share_service import share_service


def _register_device(client: TestClient) -> dict:
    resp = client.post("/auth/register-device", json={"attestation_mode": "keychain_hmac"})
    assert resp.status_code == 200
    data = resp.json()
    return {"X-Device-ID": data["device_id"], "X-Device-Token": data["device_token"]}


def test_e2ee_share_encrypt_decrypt_roundtrip_and_expiry_and_revoke():
    # Simulate phone-side AES-256-GCM encryption (matches Swift ShareCryptoService + WebCrypto)
    key = os.urandom(32)
    nonce = os.urandom(12)
    payload_obj = {
        "title": "Confidential Sync",
        "date": "2026-12-12T10:00:00Z",
        "summary": "Hinglish decision: launch next week",
        "decisions": [{"text": "Launch Monday", "evidence": "Monday final", "time_ms": 1000}],
    }
    plaintext = json.dumps(payload_obj).encode("utf-8")
    ciphertext = AESGCM(key).encrypt(nonce, plaintext, None)

    ciphertext_b64 = base64.b64encode(ciphertext).decode("ascii")
    nonce_b64 = base64.b64encode(nonce).decode("ascii")

    with TestClient(app) as client:
        owner_headers = _register_device(client)
        other_headers = _register_device(client)

        create_resp = client.post(
            "/shares",
            headers=owner_headers,
            json={
                "ciphertext_b64": ciphertext_b64,
                "nonce_b64": nonce_b64,
                "expires_in": "24h",
                "as_of": "2026-12-12T10:05:00Z",
            },
        )
        assert create_resp.status_code == 201
        created = create_resp.json()
        token = created["token"]
        # Token >= 128 bits entropy (24 random bytes urlsafe = 32 chars)
        assert len(token) >= 24

        # HTML shell serves WebCrypto decryptor (contains no plaintext meeting content)
        html_resp = client.get(f"/s/{token}")
        assert html_resp.status_code == 200
        assert "Confidential Sync" not in html_resp.text
        assert "Launch Monday" not in html_resp.text

        # Browser fetches encrypted blob and decrypts using fragment #key
        blob_resp = client.get(f"/api/shares/{token}")
        assert blob_resp.status_code == 200
        blob = blob_resp.json()
        assert blob["as_of"] == "2026-12-12T10:05:00Z"

        fetched_ct = base64.b64decode(blob["ciphertext_b64"])
        fetched_nonce = base64.b64decode(blob["nonce_b64"])
        decrypted = json.loads(AESGCM(key).decrypt(fetched_nonce, fetched_ct, None).decode("utf-8"))
        assert decrypted == payload_obj

        # Other device cannot revoke
        forbidden = client.delete(f"/shares/{token}", headers=other_headers)
        assert forbidden.status_code == 404

        # Legacy write endpoint is removed
        legacy_update = client.post(f"/p/{token}/update", json={"summary": "hacked"})
        assert legacy_update.status_code in (404, 405)

        # Owner revokes -> hard deleted immediately
        revoke_resp = client.delete(f"/shares/{token}", headers=owner_headers)
        assert revoke_resp.status_code == 204
        assert client.get(f"/api/shares/{token}").status_code == 404
        assert client.get(f"/s/{token}").status_code == 404


def test_share_expiry_hard_deletion_for_24h_7d_30d():
    key = os.urandom(32)
    nonce = os.urandom(12)
    ct = base64.b64encode(AESGCM(key).encrypt(nonce, b'{"title":"ok"}', None)).decode("ascii")
    nb = base64.b64encode(nonce).decode("ascii")

    with TestClient(app) as client:
        headers = _register_device(client)
        tok_24h = client.post(
            "/shares", headers=headers, json={"ciphertext_b64": ct, "nonce_b64": nb, "expires_in": "24h", "as_of": "now"}
        ).json()["token"]
        tok_7d = client.post(
            "/shares", headers=headers, json={"ciphertext_b64": ct, "nonce_b64": nb, "expires_in": "7d", "as_of": "now"}
        ).json()["token"]
        tok_30d = client.post(
            "/shares", headers=headers, json={"ciphertext_b64": ct, "nonce_b64": nb, "expires_in": "30d", "as_of": "now"}
        ).json()["token"]

        now = datetime.now(timezone.utc)
        # After 25h: 24h share is hard-deleted, 7d and 30d remain
        removed_1 = share_service.sweep_expired_shares(now_override=now + timedelta(hours=25))
        assert removed_1 == 1
        assert share_service.get_share_blob(tok_24h) is None
        assert share_service.get_share_blob(tok_7d) is not None
        assert share_service.get_share_blob(tok_30d) is not None

        # After 8 days: 7d is gone, 30d remains
        removed_2 = share_service.sweep_expired_shares(now_override=now + timedelta(days=8))
        assert removed_2 == 1
        assert share_service.get_share_blob(tok_7d) is None
        assert share_service.get_share_blob(tok_30d) is not None

        # After 31 days: 30d is gone
        removed_3 = share_service.sweep_expired_shares(now_override=now + timedelta(days=31))
        assert removed_3 == 1
        assert share_service.get_share_blob(tok_30d) is None
