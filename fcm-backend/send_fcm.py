#!/usr/bin/env python3
"""Send FCM data message for incoming call simulation."""

import argparse
import base64
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request


SERVICE_ACCOUNT_FILE = "firebase-admin.json"
FCM_SCOPE = "https://www.googleapis.com/auth/firebase.messaging"


def _b64encode(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def _get_access_token(sa: dict) -> str:
    now = int(time.time())
    header = _b64encode(json.dumps({"alg": "RS256", "typ": "JWT"}).encode())
    claim = _b64encode(json.dumps({
        "iss": sa["client_email"],
        "scope": FCM_SCOPE,
        "aud": sa["token_uri"],
        "iat": now,
        "exp": now + 3600,
    }).encode())

    signing_input = f"{header}.{claim}".encode()

    with tempfile.NamedTemporaryFile(delete=False, suffix=".pem", mode="w") as f:
        f.write(sa["private_key"])
        key_path = f.name

    try:
        result = subprocess.run(
            ["openssl", "dgst", "-sha256", "-sign", key_path],
            input=signing_input,
            capture_output=True,
        )
        if result.returncode != 0:
            print(f"openssl error: {result.stderr.decode()}", file=sys.stderr)
            sys.exit(1)
        signature = _b64encode(result.stdout)
    finally:
        os.unlink(key_path)

    jwt = f"{header}.{claim}.{signature}"

    payload = urllib.parse.urlencode({
        "grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer",
        "assertion": jwt,
    }).encode()

    req = urllib.request.Request(
        sa["token_uri"],
        data=payload,
        headers={"Content-Type": "application/x-www-form-urlencoded"},
    )
    with urllib.request.urlopen(req) as resp:
        return json.loads(resp.read())["access_token"]


def send_fcm(token: str, call_id: str, caller_name: str, caller_number: str) -> None:
    with open(SERVICE_ACCOUNT_FILE) as f:
        sa = json.load(f)

    project_id = sa["project_id"]
    access_token = _get_access_token(sa)

    message = {
        "message": {
            "token": token,
            "data": {
                "call_id": call_id,
                "caller_name": caller_name,
                "caller_number": caller_number,
                "type": "voip_call"
            },
            "android": {
                "priority": "HIGH",
            },
        }
    }

    url = f"https://fcm.googleapis.com/v1/projects/{project_id}/messages:send"
    body = json.dumps(message).encode()
    req = urllib.request.Request(
        url,
        data=body,
        headers={
            "Authorization": f"Bearer {access_token}",
            "Content-Type": "application/json",
        },
    )

    try:
        with urllib.request.urlopen(req) as resp:
            result = json.loads(resp.read())
            print(f"Message sent: {result['name']}")
    except urllib.error.HTTPError as e:
        error_body = e.read().decode()
        print(f"FCM error {e.code}: {error_body}", file=sys.stderr)
        sys.exit(1)


def main():
    parser = argparse.ArgumentParser(description="Send FCM data message for an incoming call.")
    parser.add_argument("--token", required=True, help="FCM device token")
    parser.add_argument("--call-id", required=True, help="Unique call ID")
    parser.add_argument("--caller-name", default="Unknown", help="Caller display name (default: Unknown)")
    parser.add_argument("--caller-number", default="", help="Caller phone number")
    args = parser.parse_args()

    send_fcm(
        token=args.token,
        call_id=args.call_id,
        caller_name=args.caller_name,
        caller_number=args.caller_number,
    )


if __name__ == "__main__":
    main()
