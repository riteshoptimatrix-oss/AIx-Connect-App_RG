from io import BytesIO
from typing import List

from PIL import Image, ImageDraw, ImageFont
import pytest
from httpx import AsyncClient


def _make_card_png(lines: List[str]) -> bytes:
    """Render a crisp synthetic business card PNG for real OCR testing."""
    img = Image.new("RGB", (900, 520), color=(255, 255, 255))
    draw = ImageDraw.Draw(img)
    font = None
    for candidate in (
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
    ):
        try:
            font = ImageFont.truetype(candidate, 28)
            break
        except OSError:
            continue
    if font is None:
        font = ImageFont.load_default()

    y = 48
    for line in lines:
        draw.text((48, y), line, fill=(20, 25, 40), font=font)
        y += 58

    buf = BytesIO()
    img.save(buf, format="PNG")
    return buf.getvalue()


async def _register_and_get_headers(client: AsyncClient) -> dict[str, str]:
    resp = await client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Ritesh Gajjar",
            "email": "scanner@example.com",
            "password": "Password123",
        },
    )
    assert resp.status_code == 201
    token = resp.json()["access_token"]
    return {"Authorization": f"Bearer {token}"}


@pytest.mark.asyncio
async def test_scan_card_front_only_and_auth_required(client: AsyncClient) -> None:
    front_bytes = _make_card_png(
        [
            "Rohan Sharma",
            "Senior Software Architect",
            "Optimatrix Solutions Pvt Ltd",
            "+91 9876543210",
            "rohan@optimatrix.in",
            "www.optimatrix.in",
        ]
    )

    unauth = await client.post(
        "/api/v1/scan-card",
        files={"front_image": ("front.png", front_bytes, "image/png")},
    )
    assert unauth.status_code in (401, 403)

    headers = await _register_and_get_headers(client)
    resp = await client.post(
        "/api/v1/scan-card",
        headers=headers,
        files={"front_image": ("front.png", front_bytes, "image/png")},
    )
    assert resp.status_code == 200
    data = resp.json()
    assert "rohan@optimatrix.in" in data["email"]
    assert any("9876543210" in p for p in data["phone_numbers"])
    assert "optimatrix.in" in data["website"].lower()
    assert data["raw_front_text"]
    assert data["raw_back_text"] == ""


@pytest.mark.asyncio
async def test_scan_card_front_and_back_deduplication(client: AsyncClient) -> None:
    headers = await _register_and_get_headers(client)
    front_bytes = _make_card_png(
        [
            "Priya Nair",
            "Product Director",
            "AIx Connect Labs",
            "+91 9811122233",
            "priya@aixconnect.io",
        ]
    )
    back_bytes = _make_card_png(
        [
            "+91 9811122233",
            "+91 9822233344",
            "Plot 42, Sector 18, Gurugram 122015",
            "https://aixconnect.io",
        ]
    )

    resp = await client.post(
        "/api/v1/scan-card",
        headers=headers,
        files={
            "front_image": ("front.png", front_bytes, "image/png"),
            "back_image": ("back.png", back_bytes, "image/png"),
        },
    )
    assert resp.status_code == 200
    data = resp.json()
    # Duplicate phone +91 9811122233 across front and back should appear only once
    digits_list = ["".join(ch for ch in p if ch.isdigit()) for p in data["phone_numbers"]]
    assert len(digits_list) == len(set(digits_list))
    assert any("9822233344" in d for d in digits_list)
    assert data["raw_back_text"] != ""


@pytest.mark.asyncio
async def test_scan_card_validation_errors(client: AsyncClient) -> None:
    headers = await _register_and_get_headers(client)

    # Unsupported extension
    bad_ext = await client.post(
        "/api/v1/scan-card",
        headers=headers,
        files={"front_image": ("notes.txt", b"hello", "text/plain")},
    )
    assert bad_ext.status_code == 415

    # Corrupted image bytes
    corrupt = await client.post(
        "/api/v1/scan-card",
        headers=headers,
        files={"front_image": ("bad.png", b"not-a-png", "image/png")},
    )
    assert corrupt.status_code == 400

    # Blank image with no readable text
    blank_buf = BytesIO()
    Image.new("RGB", (400, 250), color=(255, 255, 255)).save(blank_buf, format="PNG")
    blank = await client.post(
        "/api/v1/scan-card",
        headers=headers,
        files={"front_image": ("blank.png", blank_buf.getvalue(), "image/png")},
    )
    assert blank.status_code == 422

    # Blurry / uniform dark image rejected when auto_crop=true
    dark_buf = BytesIO()
    Image.new("RGB", (400, 250), color=(10, 10, 10)).save(dark_buf, format="PNG")
    dark = await client.post(
        "/api/v1/scan-card",
        headers=headers,
        data={"auto_crop": "true"},
        files={"front_image": ("dark.png", dark_buf.getvalue(), "image/png")},
    )
    assert dark.status_code == 422


@pytest.mark.asyncio
async def test_scan_card_auto_crop_perspective_extraction(client: AsyncClient) -> None:
    """Place a white business card on a dark background and verify auto_crop=true extracts it."""
    headers = await _register_and_get_headers(client)
    card_bytes = _make_card_png(
        [
            "Vikram Patel",
            "Managing Director",
            "Apex Digital Systems",
            "+91 9988776655",
            "vikram@apexdigital.in",
        ]
    )
    card_img = Image.open(BytesIO(card_bytes))
    canvas = Image.new("RGB", (1200, 800), color=(25, 28, 36))
    canvas.paste(card_img, (150, 140))

    buf = BytesIO()
    canvas.save(buf, format="PNG")

    resp = await client.post(
        "/api/v1/scan-card",
        headers=headers,
        data={"auto_crop": "true"},
        files={"front_image": ("camera_frame.png", buf.getvalue(), "image/png")},
    )
    assert resp.status_code == 200
    data = resp.json()
    assert "vikram@apexdigital.in" in data["email"]
    assert any("9988776655" in p for p in data["phone_numbers"])


@pytest.mark.asyncio
async def test_save_get_update_and_idempotency(client: AsyncClient) -> None:
    headers = await _register_and_get_headers(client)
    payload = {
        "full_name": "Priya Nair",
        "company": "AIx Connect Labs",
        "designation": "Product Director",
        "phone_numbers": ["+91 9811122233", "+91 9811122233"],
        "email": "priya@aixconnect.io",
        "website": "https://aixconnect.io",
        "address": "Plot 42, Sector 18, Gurugram",
        "other_info": "",
        "client_request_id": "req-abc-123",
    }

    saved1 = await client.post("/api/v1/scan-card/save", headers=headers, json=payload)
    assert saved1.status_code == 201
    contact_id = saved1.json()["id"]
    assert len(saved1.json()["phone_numbers"]) == 1

    # Duplicate submit with same client_request_id returns same contact instead of duplicating
    saved2 = await client.post("/api/v1/scan-card/save", headers=headers, json=payload)
    assert saved2.status_code == 201
    assert saved2.json()["id"] == contact_id

    fetched = await client.get(f"/api/v1/scan-card/{contact_id}", headers=headers)
    assert fetched.status_code == 200
    assert fetched.json()["full_name"] == "Priya Nair"

    updated = await client.put(
        f"/api/v1/scan-card/{contact_id}",
        headers=headers,
        json={
            **payload,
            "designation": "VP of Product",
        },
    )
    assert updated.status_code == 200
    assert updated.json()["designation"] == "VP of Product"

    # List contacts & search filter
    listed = await client.get("/api/v1/contacts", headers=headers)
    assert listed.status_code == 200
    assert len(listed.json()["items"]) == 1
    assert listed.json()["items"][0]["company"] == "AIx Connect Labs"

    searched = await client.get("/api/v1/contacts?q=9811122233", headers=headers)
    assert searched.status_code == 200
    assert len(searched.json()["items"]) == 1

    # Delete contact
    deleted = await client.delete(f"/api/v1/contacts/{contact_id}", headers=headers)
    assert deleted.status_code == 200
    listed_after = await client.get("/api/v1/contacts", headers=headers)
    assert listed_after.json()["items"] == []
