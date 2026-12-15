"""Live Firebase Auth + Cloud Firestore REST client for SkyWorker preview server."""

import json
import re
import secrets
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional, Tuple

FIREBASE_API_KEY = "AIzaSyCI9gvJoyDEFOLNKu9nUQUpZmuK30HnbOE"
FIREBASE_PROJECT_ID = "skyworker-953f6"
AUTH_BASE = "https://identitytoolkit.googleapis.com/v1"
TOKEN_BASE = "https://securetoken.googleapis.com/v1"
FS_BASE = f"https://firestore.googleapis.com/v1/projects/{FIREBASE_PROJECT_ID}/databases/(default)/documents"
COLLECTION = "shared_rosters"

_INVITE_CHARS = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
_INVITE_RE = re.compile(r"^SKY-[A-Z2-9]{6}$")


def generate_invite_code() -> str:
    return "SKY-" + "".join(secrets.choice(_INVITE_CHARS) for _ in range(6))


def _http_json(
    method: str,
    url: str,
    body: Optional[Dict[str, Any]] = None,
    token: Optional[str] = None,
    timeout: int = 15,
) -> Tuple[int, Any]:
    headers: Dict[str, str] = {}
    data: Optional[bytes] = None
    if body is not None:
        headers["Content-Type"] = "application/json"
        data = json.dumps(body, ensure_ascii=False).encode("utf-8")
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode("utf-8")
            return resp.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode("utf-8")
        try:
            return exc.code, json.loads(raw)
        except Exception:
            return exc.code, {"error": {"message": raw}}


def _extract_error(data: Any, fallback: str = "Firebase 操作失敗") -> str:
    if isinstance(data, dict):
        err = data.get("error")
        if isinstance(err, dict):
            return str(err.get("message") or fallback)
        if isinstance(err, str):
            return err
    return fallback


def _to_fs_value(val: Any) -> Dict[str, Any]:
    if val is None:
        return {"nullValue": None}
    if isinstance(val, bool):
        return {"booleanValue": val}
    if isinstance(val, int):
        return {"integerValue": str(val)}
    if isinstance(val, float):
        return {"doubleValue": val}
    if isinstance(val, str):
        return {"stringValue": val}
    if isinstance(val, list):
        return {"arrayValue": {"values": [_to_fs_value(v) for v in val]}}
    if isinstance(val, dict):
        return {"mapValue": {"fields": {str(k): _to_fs_value(v) for k, v in val.items()}}}
    return {"stringValue": str(val)}


def _from_fs_value(fs_val: Dict[str, Any]) -> Any:
    if "nullValue" in fs_val:
        return None
    if "booleanValue" in fs_val:
        return bool(fs_val["booleanValue"])
    if "integerValue" in fs_val:
        try:
            return int(fs_val["integerValue"])
        except Exception:
            return 0
    if "doubleValue" in fs_val:
        return float(fs_val["doubleValue"])
    if "stringValue" in fs_val:
        return fs_val["stringValue"]
    if "timestampValue" in fs_val:
        return fs_val["timestampValue"]
    if "arrayValue" in fs_val:
        return [_from_fs_value(v) for v in fs_val["arrayValue"].get("values", [])]
    if "mapValue" in fs_val:
        return {k: _from_fs_value(v) for k, v in fs_val["mapValue"].get("fields", {}).items()}
    return None


def _doc_to_roster(doc_obj: Dict[str, Any]) -> Dict[str, Any]:
    name_path = str(doc_obj.get("name", ""))
    doc_id = name_path.rsplit("/", 1)[-1] if "/" in name_path else ""
    fields = doc_obj.get("fields", {})
    parsed = {k: _from_fs_value(v) for k, v in fields.items()}
    return {
        "inviteCode": str(parsed.get("inviteCode") or doc_id).strip().upper(),
        "ownerUid": str(parsed.get("ownerUid") or ""),
        "ownerName": str(parsed.get("ownerName") or "親友班表").strip() or "親友班表",
        "ownerEmail": str(parsed.get("ownerEmail") or "").strip().lower(),
        "updatedAt": str(parsed.get("updatedAt") or datetime.now(timezone.utc).isoformat()),
        "events": parsed.get("events") if isinstance(parsed.get("events"), list) else [],
    }


def _roster_to_fs_doc(
    invite_code: str,
    owner_uid: str,
    owner_name: str,
    owner_email: str,
    events: List[Dict[str, Any]],
    updated_at: str,
) -> Dict[str, Any]:
    return {
        "fields": {
            "inviteCode": _to_fs_value(invite_code),
            "ownerUid": _to_fs_value(owner_uid),
            "ownerName": _to_fs_value(owner_name),
            "ownerEmail": _to_fs_value(owner_email),
            "updatedAt": _to_fs_value(updated_at),
            "events": _to_fs_value(events),
        }
    }


def refresh_id_token(refresh_token: str) -> Optional[Tuple[str, str, str]]:
    if not refresh_token:
        return None
    st, data = _http_json(
        "POST",
        f"{TOKEN_BASE}/token?key={FIREBASE_API_KEY}",
        {"grant_type": "refresh_token", "refresh_token": refresh_token},
    )
    if st == 200 and isinstance(data, dict) and data.get("id_token"):
        return data["id_token"], data.get("refresh_token", refresh_token), data.get("user_id", "")
    return None


def sign_in_anonymously() -> Dict[str, str]:
    st, data = _http_json(
        "POST",
        f"{AUTH_BASE}/accounts:signUp?key={FIREBASE_API_KEY}",
        {"returnSecureToken": True},
    )
    if st != 200:
        raise RuntimeError(_extract_error(data, "Firebase 匿名登入失敗"))
    return {
        "idToken": data["idToken"],
        "refreshToken": data.get("refreshToken", ""),
        "uid": data["localId"],
        "email": "",
    }


def _ensure_session(
    id_token: str,
    refresh_token: str,
    uid: str,
) -> Dict[str, str]:
    if id_token and uid:
        # Verify token still valid; if not, refresh
        st, info = _http_json(
            "POST",
            f"{AUTH_BASE}/accounts:lookup?key={FIREBASE_API_KEY}",
            {"idToken": id_token},
        )
        if st == 200 and info.get("users"):
            u = info["users"][0]
            return {
                "idToken": id_token,
                "refreshToken": refresh_token,
                "uid": u.get("localId", uid),
                "email": u.get("email", ""),
            }
    if refresh_token:
        refreshed = refresh_id_token(refresh_token)
        if refreshed:
            new_tok, new_ref, new_uid = refreshed
            return {"idToken": new_tok, "refreshToken": new_ref, "uid": new_uid or uid, "email": ""}
    return sign_in_anonymously()


def find_owner_roster(uid: str, id_token: str) -> Optional[Dict[str, Any]]:
    st, qres = _http_json(
        "POST",
        f"{FS_BASE}:runQuery",
        {
            "structuredQuery": {
                "from": [{"collectionId": COLLECTION}],
                "where": {
                    "fieldFilter": {
                        "field": {"fieldPath": "ownerUid"},
                        "op": "EQUAL",
                        "value": {"stringValue": uid},
                    }
                },
                "limit": 1,
            }
        },
        token=id_token,
    )
    if st == 200 and isinstance(qres, list):
        for row in qres:
            if isinstance(row, dict) and "document" in row:
                return _doc_to_roster(row["document"])
    return None


def fetch_roster(invite_code: str) -> Optional[Dict[str, Any]]:
    code = invite_code.strip().upper()
    if not code:
        return None
    st, data = _http_json(
        "GET",
        f"{FS_BASE}/{COLLECTION}/{urllib.parse.quote(code, safe='')}",
    )
    if st == 200 and isinstance(data, dict) and "fields" in data:
        return _doc_to_roster(data)
    if st == 404:
        return None
    raise RuntimeError(_extract_error(data, f"Firestore 查詢失敗 (HTTP {st})"))


def ensure_owner_roster(
    id_token: str,
    refresh_token: str,
    uid: str,
    preferred_code: str,
    owner_name: str,
    local_events: List[Dict[str, Any]],
) -> Dict[str, Any]:
    sess = _ensure_session(id_token, refresh_token, uid)
    existing = find_owner_roster(sess["uid"], sess["idToken"])
    if existing:
        return {
            **existing,
            "idToken": sess["idToken"],
            "refreshToken": sess["refreshToken"],
            "uid": sess["uid"],
            "restoredFromCloud": True,
        }

    candidate = preferred_code.strip().upper()
    if not _INVITE_RE.match(candidate):
        candidate = generate_invite_code()
    safe_name = owner_name.strip() or "我的飛行班表"
    now_iso = datetime.now(timezone.utc).isoformat()

    for _ in range(6):
        check = fetch_roster(candidate)
        if check is not None and check.get("ownerUid") != sess["uid"]:
            candidate = generate_invite_code()
            continue
        doc_body = _roster_to_fs_doc(
            invite_code=candidate,
            owner_uid=sess["uid"],
            owner_name=safe_name,
            owner_email=sess.get("email", ""),
            events=local_events,
            updated_at=now_iso,
        )
        st, resp = _http_json(
            "PATCH",
            f"{FS_BASE}/{COLLECTION}/{urllib.parse.quote(candidate, safe='')}",
            doc_body,
            token=sess["idToken"],
        )
        if st == 200:
            return {
                "inviteCode": candidate,
                "ownerUid": sess["uid"],
                "ownerName": safe_name,
                "ownerEmail": sess.get("email", ""),
                "updatedAt": now_iso,
                "events": local_events,
                "idToken": sess["idToken"],
                "refreshToken": sess["refreshToken"],
                "uid": sess["uid"],
                "restoredFromCloud": False,
            }
        if st in (403, 409):
            candidate = generate_invite_code()
            continue
        raise RuntimeError(_extract_error(resp, f"建立邀請碼失敗 (HTTP {st})"))

    raise RuntimeError("無法產生唯一邀請碼，請稍後再試")


def bind_or_sign_in_email(
    email: str,
    password: str,
    id_token: str,
    refresh_token: str,
    uid: str,
    preferred_code: str,
    owner_name: str,
    local_events: List[Dict[str, Any]],
) -> Dict[str, Any]:
    norm_email = email.strip().lower()
    if not norm_email or "@" not in norm_email:
        raise ValueError("請輸入有效的 Email 信箱")
    if len(password) < 6:
        raise ValueError("密碼長度至少需 6 個字元")

    sess: Optional[Dict[str, str]] = None

    # 1. If user currently has an anonymous session, try linkWithCredential (accounts:signUp with idToken)
    if id_token:
        st, data = _http_json(
            "POST",
            f"{AUTH_BASE}/accounts:signUp?key={FIREBASE_API_KEY}",
            {
                "idToken": id_token,
                "email": norm_email,
                "password": password,
                "returnSecureToken": True,
            },
        )
        if st == 200:
            sess = {
                "idToken": data["idToken"],
                "refreshToken": data.get("refreshToken", refresh_token),
                "uid": data["localId"],
                "email": norm_email,
            }
        else:
            msg = _extract_error(data, "")
            if "EMAIL_EXISTS" in msg:
                # Existing email -> sign in to restore
                st2, d2 = _http_json(
                    "POST",
                    f"{AUTH_BASE}/accounts:signInWithPassword?key={FIREBASE_API_KEY}",
                    {"email": norm_email, "password": password, "returnSecureToken": True},
                )
                if st2 != 200:
                    raise RuntimeError(_extract_error(d2, "此 Email 已註冊，但密碼不正確"))
                sess = {
                    "idToken": d2["idToken"],
                    "refreshToken": d2.get("refreshToken", ""),
                    "uid": d2["localId"],
                    "email": norm_email,
                }
            elif "INVALID_ID_TOKEN" not in msg and "TOKEN_EXPIRED" not in msg:
                raise RuntimeError(msg or "Email 綁定失敗")

    # 2. Otherwise sign in with Email/Password, or create new account if not registered yet
    if sess is None:
        st, d = _http_json(
            "POST",
            f"{AUTH_BASE}/accounts:signInWithPassword?key={FIREBASE_API_KEY}",
            {"email": norm_email, "password": password, "returnSecureToken": True},
        )
        if st == 200:
            sess = {
                "idToken": d["idToken"],
                "refreshToken": d.get("refreshToken", ""),
                "uid": d["localId"],
                "email": norm_email,
            }
        else:
            st_c, dc = _http_json(
                "POST",
                f"{AUTH_BASE}/accounts:signUp?key={FIREBASE_API_KEY}",
                {"email": norm_email, "password": password, "returnSecureToken": True},
            )
            if st_c == 200:
                sess = {
                    "idToken": dc["idToken"],
                    "refreshToken": dc.get("refreshToken", ""),
                    "uid": dc["localId"],
                    "email": norm_email,
                }
            else:
                msg_c = _extract_error(dc, "")
                if "EMAIL_EXISTS" in msg_c:
                    raise RuntimeError("此 Email 已註冊，但密碼不正確")
                raise RuntimeError(msg_c or _extract_error(d, "Email 登入／註冊失敗"))

    profile = ensure_owner_roster(
        id_token=sess["idToken"],
        refresh_token=sess["refreshToken"],
        uid=sess["uid"],
        preferred_code=preferred_code,
        owner_name=owner_name,
        local_events=local_events,
    )

    # Ensure ownerEmail is written on the Firestore doc
    now_iso = datetime.now(timezone.utc).isoformat()
    doc_body = _roster_to_fs_doc(
        invite_code=profile["inviteCode"],
        owner_uid=sess["uid"],
        owner_name=profile["ownerName"],
        owner_email=norm_email,
        events=profile["events"],
        updated_at=profile["updatedAt"] if profile["restoredFromCloud"] else now_iso,
    )
    _http_json(
        "PATCH",
        f"{FS_BASE}/{COLLECTION}/{urllib.parse.quote(profile['inviteCode'], safe='')}",
        doc_body,
        token=sess["idToken"],
    )
    profile["ownerEmail"] = norm_email
    return profile


def publish_and_verify(
    id_token: str,
    refresh_token: str,
    uid: str,
    invite_code: str,
    owner_name: str,
    owner_email: str,
    events: List[Dict[str, Any]],
) -> Dict[str, Any]:
    profile = ensure_owner_roster(
        id_token=id_token,
        refresh_token=refresh_token,
        uid=uid,
        preferred_code=invite_code,
        owner_name=owner_name,
        local_events=events,
    )
    code = profile["inviteCode"]
    safe_name = owner_name.strip() or profile.get("ownerName", "我的飛行班表")
    safe_email = owner_email.strip().lower() or profile.get("ownerEmail", "")
    now_iso = datetime.now(timezone.utc).isoformat()

    doc_body = _roster_to_fs_doc(
        invite_code=code,
        owner_uid=profile["uid"],
        owner_name=safe_name,
        owner_email=safe_email,
        events=events,
        updated_at=now_iso,
    )
    st, resp = _http_json(
        "PATCH",
        f"{FS_BASE}/{COLLECTION}/{urllib.parse.quote(code, safe='')}",
        doc_body,
        token=profile["idToken"],
    )
    if st != 200:
        return {
            "verified": False,
            "inviteCode": code,
            "idToken": profile["idToken"],
            "refreshToken": profile["refreshToken"],
            "uid": profile["uid"],
            "message": f"Firebase 寫入失敗：{_extract_error(resp, f'HTTP {st}')}",
        }

    # Verify by reading back unauthenticated (exact same path Family Mode uses)
    remote = fetch_roster(code)
    if remote is None:
        return {
            "verified": False,
            "inviteCode": code,
            "idToken": profile["idToken"],
            "refreshToken": profile["refreshToken"],
            "uid": profile["uid"],
            "message": "Firebase 雲端回查找不到剛上傳的班表資料。",
        }
    if remote["inviteCode"] != code or len(remote["events"]) != len(events):
        return {
            "verified": False,
            "inviteCode": code,
            "idToken": profile["idToken"],
            "refreshToken": profile["refreshToken"],
            "uid": profile["uid"],
            "message": "Firebase 雲端回查比對筆數不一致。",
        }

    return {
        "verified": True,
        "inviteCode": code,
        "idToken": profile["idToken"],
        "refreshToken": profile["refreshToken"],
        "uid": profile["uid"],
        "subscription": remote,
        "message": f"上傳成功！已與真實 Firebase（{FIREBASE_PROJECT_ID}）比對確認（邀請碼 {code} · 共 {len(remote['events'])} 筆行程），親友端將自動即時同步。",
    }


def reset_invite_code(
    id_token: str,
    refresh_token: str,
    uid: str,
    old_invite_code: str,
    owner_name: str,
    owner_email: str,
    events: List[Dict[str, Any]],
) -> Dict[str, Any]:
    sess = _ensure_session(id_token, refresh_token, uid)
    old_code = old_invite_code.strip().upper()
    safe_name = owner_name.strip() or "我的飛行班表"
    safe_email = owner_email.strip().lower() or sess.get("email", "")
    now_iso = datetime.now(timezone.utc).isoformat()

    new_code = generate_invite_code()
    for _ in range(6):
        if new_code == old_code or fetch_roster(new_code) is not None:
            new_code = generate_invite_code()
            continue
        doc_body = _roster_to_fs_doc(
            invite_code=new_code,
            owner_uid=sess["uid"],
            owner_name=safe_name,
            owner_email=safe_email,
            events=events,
            updated_at=now_iso,
        )
        st, resp = _http_json(
            "PATCH",
            f"{FS_BASE}/{COLLECTION}/{urllib.parse.quote(new_code, safe='')}",
            doc_body,
            token=sess["idToken"],
        )
        if st == 200:
            if old_code and old_code != new_code:
                _http_json(
                    "DELETE",
                    f"{FS_BASE}/{COLLECTION}/{urllib.parse.quote(old_code, safe='')}",
                    token=sess["idToken"],
                )
            return {
                "inviteCode": new_code,
                "updatedAt": now_iso,
                "idToken": sess["idToken"],
                "refreshToken": sess["refreshToken"],
                "uid": sess["uid"],
            }
        new_code = generate_invite_code()

    raise RuntimeError("重設邀請碼失敗，請稍後再試")
