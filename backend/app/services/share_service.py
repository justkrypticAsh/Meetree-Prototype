import secrets
from datetime import datetime, timedelta, timezone
from typing import Optional

from backend.app.core.database import get_db_connection
from backend.app.core.schemas import ShareBlobResponse, ShareCreateRequest, ShareCreateResponse

EXPIRY_HOURS_MAP = {
    "24h": 24,
    "7d": 24 * 7,
    "30d": 24 * 30,
}


class ShareService:
    """
    Stores strictly AES-GCM ciphertext blobs only.
    The decryption key lives exclusively in the URL #key fragment so the server cannot read shared content.
    """

    def create_share(self, device_id: str, req: ShareCreateRequest) -> ShareCreateResponse:
        # >= 128 bits entropy (24 bytes = 192 bits)
        token = secrets.token_urlsafe(24)
        hours = EXPIRY_HOURS_MAP.get(req.expires_in, 24 * 7)
        now = datetime.now(timezone.utc)
        expires_at = (now + timedelta(hours=hours)).isoformat()

        conn = get_db_connection()
        cursor = conn.cursor()
        cursor.execute(
            """
            INSERT INTO share_blobs (token, device_id, ciphertext_b64, nonce_b64, as_of, created_at, expires_at)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """,
            (token, device_id, req.ciphertext_b64, req.nonce_b64, req.as_of, now.isoformat(), expires_at),
        )
        conn.commit()
        conn.close()

        return ShareCreateResponse(
            token=token,
            share_path=f"/s/{token}",
            expires_at=expires_at,
            as_of=req.as_of,
        )

    def get_share_blob(self, token: str, now_override: Optional[datetime] = None) -> Optional[ShareBlobResponse]:
        now_str = (now_override or datetime.now(timezone.utc)).isoformat()
        conn = get_db_connection()
        cursor = conn.cursor()
        cursor.execute("SELECT * FROM share_blobs WHERE token = ?", (token,))
        row = cursor.fetchone()
        if not row:
            conn.close()
            return None

        if row["expires_at"] <= now_str:
            # Hard delete immediately upon expiry
            cursor.execute("DELETE FROM share_blobs WHERE token = ?", (token,))
            conn.commit()
            conn.close()
            return None

        conn.close()
        return ShareBlobResponse(
            ciphertext_b64=row["ciphertext_b64"],
            nonce_b64=row["nonce_b64"],
            as_of=row["as_of"],
            expires_at=row["expires_at"],
        )

    def revoke_share(self, token: str, device_id: str) -> bool:
        conn = get_db_connection()
        cursor = conn.cursor()
        cursor.execute("DELETE FROM share_blobs WHERE token = ? AND device_id = ?", (token, device_id))
        deleted = cursor.rowcount > 0
        conn.commit()
        conn.close()
        return deleted

    def sweep_expired_shares(self, now_override: Optional[datetime] = None) -> int:
        now_str = (now_override or datetime.now(timezone.utc)).isoformat()
        conn = get_db_connection()
        cursor = conn.cursor()
        cursor.execute("DELETE FROM share_blobs WHERE expires_at <= ?", (now_str,))
        removed = cursor.rowcount
        conn.commit()
        conn.close()
        return removed


def render_encrypted_share_html(token: str) -> str:
    safe_token = "".join(c for c in token if c.isalnum() or c in "-_")
    return f"""<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>Meetree Shared Meeting Notes</title>
  <style>
    :root {{
      --bg: #F2F2F7; --card: #FFFFFF; --text: #1C1C1E; --sub: #6E6E73;
      --accent: #F0645A; --border: #E5E5EA;
    }}
    @media (prefers-color-scheme: dark) {{
      :root {{
        --bg: #000000; --card: #1C1C1E; --text: #FFFFFF; --sub: #8E8E93;
        --accent: #F56D63; --border: #2C2C2E;
      }}
    }}
    * {{ box-sizing: border-box; margin: 0; padding: 0; }}
    body {{
      font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
      background: var(--bg); color: var(--text); line-height: 1.5;
      padding: 20px 16px 48px; max-width: 680px; margin: 0 auto;
    }}
    .badge {{
      display: inline-block; font-size: 11px; font-weight: 700; text-transform: uppercase;
      color: var(--accent); background: rgba(240,100,90,0.12); padding: 4px 10px; border-radius: 999px;
      margin-bottom: 10px;
    }}
    .card {{
      background: var(--card); border: 1px solid var(--border); border-radius: 16px;
      padding: 18px; margin-top: 14px;
    }}
    h1 {{ font-size: 26px; font-weight: 700; letter-spacing: -0.4px; }}
    h2 {{ font-size: 14px; text-transform: uppercase; letter-spacing: 0.5px; color: var(--sub); margin-bottom: 8px; }}
    .meta {{ font-size: 13px; color: var(--sub); margin-top: 4px; }}
    ul {{ padding-left: 18px; }}
    li {{ margin-bottom: 6px; }}
    .quote {{ font-size: 12px; color: var(--sub); font-style: italic; display: block; margin-top: 2px; }}
    .error {{ color: #D70015; font-weight: 600; }}
  </style>
</head>
<body>
  <div class="badge">Meetree &bull; Encrypted Read-Only Share</div>
  <div id="app" class="card">Decrypting meeting notes in your browser...</div>

  <script>
    function b64UrlToBytes(str) {{
      const pad = '='.repeat((4 - (str.length % 4)) % 4);
      const b64 = (str + pad).replace(/-/g, '+').replace(/_/g, '/');
      const bin = atob(b64);
      const arr = new Uint8Array(bin.length);
      for (let i = 0; i < bin.length; i++) arr[i] = bin.charCodeAt(i);
      return arr;
    }}

    function escapeHtml(s) {{
      return String(s).replace(/[&<>"']/g, m => ({{'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}}[m]));
    }}

    async function loadAndDecrypt() {{
      const app = document.getElementById('app');
      try {{
        const hash = window.location.hash || '';
        const params = new URLSearchParams(hash.startsWith('#') ? hash.slice(1) : hash);
        const keyParam = params.get('key');
        if (!keyParam) {{
          app.innerHTML = '<p class="error">Missing decryption key in URL fragment (#key).</p>';
          return;
        }}

        const res = await fetch('/api/shares/{safe_token}');
        if (!res.ok) {{
          app.innerHTML = '<p class="error">This link has expired or been revoked.</p>';
          return;
        }}
        const blob = await res.json();
        const keyBytes = b64UrlToBytes(keyParam);
        const nonceBytes = b64UrlToBytes(blob.nonce_b64);
        const cipherBytes = b64UrlToBytes(blob.ciphertext_b64);

        const cryptoKey = await crypto.subtle.importKey('raw', keyBytes, 'AES-GCM', false, ['decrypt']);
        const plainBuf = await crypto.subtle.decrypt({{ name: 'AES-GCM', iv: nonceBytes }}, cryptoKey, cipherBytes);
        const mom = JSON.parse(new TextDecoder().decode(plainBuf));

        let html = `
          <h1>${{escapeHtml(mom.title || 'Meeting Notes')}}</h1>
          <div class="meta">As of: ${{escapeHtml(blob.as_of)}} &bull; Expires: ${{escapeHtml(blob.expires_at)}}</div>
          <div class="card"><h2>Summary</h2><p>${{escapeHtml(mom.summary || '')}}</p></div>
        `;

        const renderList = (title, items, fmt) => {{
          if (!items || !items.length) return '';
          return `<div class="card"><h2>${{title}}</h2><ul>${{items.map(fmt).join('')}}</ul></div>`;
        }};

        html += renderList('Key Points', mom.key_points, p => `<li>${{escapeHtml(p)}}</li>`);
        html += renderList('Decisions', mom.decisions, d => `<li>${{escapeHtml(d.text)}}<span class="quote">"${{escapeHtml(d.evidence || '')}}"</span></li>`);
        html += renderList('Open Questions', mom.open_questions, q => `<li>${{escapeHtml(q.text)}}</li>`);
        html += renderList('Action Items', mom.action_items, a => `<li>[${{escapeHtml(a.status || 'open')}}] ${{escapeHtml(a.text)}}</li>`);

        app.outerHTML = html;
      }} catch (e) {{
        app.innerHTML = '<p class="error">Unable to decrypt shared notes. Link may be invalid or corrupted.</p>';
      }}
    }}
    loadAndDecrypt();
  </script>
</body>
</html>"""


share_service = ShareService()
