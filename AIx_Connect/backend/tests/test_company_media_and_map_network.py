import pytest


async def _register_and_auth(client, full_name: str, email: str, password: str = "Pass12345"):
    res = await client.post(
        "/api/v1/auth/register",
        json={"full_name": full_name, "email": email, "password": password},
    )
    assert res.status_code == 201, res.text
    data = res.json()
    return {
        "user": data["user"],
        "token": data["access_token"],
        "headers": {"Authorization": f"Bearer {data['access_token']}"},
    }


async def _connect_users(client, sender_auth, receiver_auth):
    req_res = await client.post(
        "/api/v1/connections/requests",
        json={"receiver_id": receiver_auth["user"]["id"]},
        headers=sender_auth["headers"],
    )
    assert req_res.status_code == 201, req_res.text
    req_id = req_res.json()["request_id"]
    acc_res = await client.post(
        f"/api/v1/connections/requests/{req_id}/accept",
        headers=receiver_auth["headers"],
    )
    assert acc_res.status_code == 200, acc_res.text


@pytest.mark.asyncio
async def test_company_media_upload_list_update_stream_delete_and_auth(client):
    owner = await _register_and_auth(client, "Aarav Studio", "aarav_media@example.com")
    conn = await _register_and_auth(client, "Diya Mehta", "diya_media@example.com")
    stranger = await _register_and_auth(client, "Rohan Outsider", "rohan_media@example.com")

    pdf_bytes = b"%PDF-1.4\nCompany Brochure 2026 Content\n%%EOF"
    img_bytes = b"\xff\xd8\xff\xe0\x00\x10JFIF_MOCK_IMAGE"
    vid_bytes = b"\x00\x00\x00\x18ftypmp42MOCK_VIDEO_STREAM"

    # Upload document (network)
    up_pdf = await client.post(
        "/api/v1/media/upload",
        files={"file": ("brochure.pdf", pdf_bytes, "application/pdf")},
        data={
            "title": "Company Brochure",
            "description": "Services & pricing deck",
            "media_type": "document",
            "visibility": "network",
        },
        headers=owner["headers"],
    )
    assert up_pdf.status_code == 201, up_pdf.text
    pdf_item = up_pdf.json()
    assert pdf_item["media_type"] == "document"
    assert pdf_item["visibility"] == "network"
    assert pdf_item["file_size"] == len(pdf_bytes)
    assert pdf_item["download_path"] == f"/media/{pdf_item['id']}/file"

    # Upload image (network)
    up_img = await client.post(
        "/api/v1/media/upload",
        files={"file": ("showroom.jpg", img_bytes, "image/jpeg")},
        data={
            "title": "Showroom Photo",
            "media_type": "image",
            "visibility": "network",
        },
        headers=owner["headers"],
    )
    assert up_img.status_code == 201, up_img.text
    assert up_img.json()["media_type"] == "image"

    # Upload private video
    up_vid = await client.post(
        "/api/v1/media/upload",
        files={"file": ("strategy.mp4", vid_bytes, "video/mp4")},
        data={
            "title": "Internal Strategy Video",
            "media_type": "video",
            "visibility": "private",
        },
        headers=owner["headers"],
    )
    assert up_vid.status_code == 201, up_vid.text
    vid_item = up_vid.json()
    assert vid_item["media_type"] == "video"
    assert vid_item["visibility"] == "private"

    # Owner lists all and filters by type
    my_all = await client.get("/api/v1/media/my", headers=owner["headers"])
    assert my_all.status_code == 200
    body_all = my_all.json()
    assert body_all["total_count"] == 3
    assert body_all["counts_by_type"] == {
        "document": 1,
        "image": 1,
        "video": 1,
        "other": 0,
    }

    my_imgs = await client.get(
        "/api/v1/media/my",
        params={"media_type": "image"},
        headers=owner["headers"],
    )
    assert my_imgs.status_code == 200
    assert [it["title"] for it in my_imgs.json()["items"]] == ["Showroom Photo"]

    # Update title as owner succeeds; stranger rejected
    patch_stranger = await client.patch(
        f"/api/v1/media/{pdf_item['id']}",
        json={"title": "Hacked Title"},
        headers=stranger["headers"],
    )
    assert patch_stranger.status_code == 403

    patch_ok = await client.patch(
        f"/api/v1/media/{pdf_item['id']}",
        json={"title": "Company Brochure 2026"},
        headers=owner["headers"],
    )
    assert patch_ok.status_code == 200
    assert patch_ok.json()["title"] == "Company Brochure 2026"

    # Unauthenticated & stranger access blocked
    unauth_stream = await client.get(f"/api/v1/media/{pdf_item['id']}/file")
    assert unauth_stream.status_code == 401

    stranger_explore = await client.get(
        "/api/v1/media/explorer",
        params={"owner_user_id": owner["user"]["id"]},
        headers=stranger["headers"],
    )
    assert stranger_explore.status_code == 403

    stranger_stream = await client.get(
        f"/api/v1/media/{pdf_item['id']}/file",
        headers=stranger["headers"],
    )
    assert stranger_stream.status_code == 403

    # Connect owner and conn -> conn sees ONLY network items, private video hidden
    await _connect_users(client, owner, conn)

    conn_explore = await client.get(
        "/api/v1/media/explorer",
        params={"owner_user_id": owner["user"]["id"]},
        headers=conn["headers"],
    )
    assert conn_explore.status_code == 200, conn_explore.text
    exp_body = conn_explore.json()
    assert exp_body["profile"]["owner_user_id"] == owner["user"]["id"]
    assert exp_body["total_count"] == 2
    assert {it["media_type"] for it in exp_body["items"]} == {"document", "image"}

    # Stream using Bearer header and ?token= query param
    stream_hdr = await client.get(
        f"/api/v1/media/{pdf_item['id']}/file",
        headers=conn["headers"],
    )
    assert stream_hdr.status_code == 200
    assert stream_hdr.content == pdf_bytes

    stream_tok = await client.get(
        f"/api/v1/media/{pdf_item['id']}/file",
        params={"token": conn["token"]},
    )
    assert stream_tok.status_code == 200
    assert stream_tok.content == pdf_bytes

    # Connection still cannot stream private video
    conn_private = await client.get(
        f"/api/v1/media/{vid_item['id']}/file",
        headers=conn["headers"],
    )
    assert conn_private.status_code == 403

    # Owner deletes brochure -> GridFS file gone (404)
    del_res = await client.delete(
        f"/api/v1/media/{pdf_item['id']}",
        headers=owner["headers"],
    )
    assert del_res.status_code == 200

    after_del_stream = await client.get(
        f"/api/v1/media/{pdf_item['id']}/file",
        headers=owner["headers"],
    )
    assert after_del_stream.status_code == 404


@pytest.mark.asyncio
async def test_ask_my_network_and_connections_reflected_on_map_with_media_explorer(client):
    owner = await _register_and_auth(client, "Ritesh Gajjar", "ritesh_map@example.com")
    meera = await _register_and_auth(client, "Meera Kapoor", "meera_map@example.com")

    # Configure business profiles with Google Maps coords so geocoding is deterministic
    await client.put(
        "/api/v1/profile/business",
        json={
            "full_name": "Ritesh Gajjar",
            "business_name": "Optimatrix Solutions",
            "mobile_number": "9898000011",
            "additional_mobile_numbers": [],
            "business_address": "Prahlad Nagar, Ahmedabad",
            "google_maps_link": "https://maps.google.com/?q=23.0128,72.5118",
            "business_categories": ["IT & Software"],
        },
        headers=owner["headers"],
    )
    await client.put(
        "/api/v1/profile/business",
        json={
            "full_name": "Meera Kapoor",
            "business_name": "Kapoor Interior Studio",
            "mobile_number": "9820011223",
            "additional_mobile_numbers": [],
            "business_address": "Plot 7, Corporate Rd, Prahlad Nagar, Ahmedabad",
            "website": "https://kapoorinteriors.in",
            "google_maps_link": "https://maps.google.com/?q=23.0155,72.5155",
            "business_categories": ["Interior Design", "Architecture"],
        },
        headers=meera["headers"],
    )

    # Meera uploads 2 network-visible company files (PDF + image)
    await client.post(
        "/api/v1/media/upload",
        files={"file": ("portfolio.pdf", b"%PDF-portfolio", "application/pdf")},
        data={"title": "Design Portfolio PDF", "media_type": "document", "visibility": "network"},
        headers=meera["headers"],
    )
    await client.post(
        "/api/v1/media/upload",
        files={"file": ("lobby.jpg", b"\xff\xd8\xff\xe0lobby", "image/jpeg")},
        data={"title": "Lobby Render", "media_type": "image", "visibility": "network"},
        headers=meera["headers"],
    )

    # Connect owner and Meera
    await _connect_users(client, owner, meera)

    # Owner also creates a saved manual contact with an attached document
    contact_res = await client.post(
        "/api/v1/contacts",
        json={
            "full_name": "Vikram Builders",
            "company": "Apex Structural Ltd",
            "designation": "Civil Contractor",
            "phone_numbers": ["9876500111"],
            "address": "Plot 12, Corporate Rd, Prahlad Nagar, Ahmedabad",
            "area": "Prahlad Nagar",
            "plot_no": "Plot 12",
            "latitude": 23.0140,
            "longitude": 72.5130,
            "map_url": "https://maps.google.com/?q=23.0140,72.5130",
            "is_scanned_card": False,
        },
        headers=owner["headers"],
    )
    assert contact_res.status_code == 201, contact_res.text
    vikram_id = contact_res.json()["id"]

    attach_res = await client.post(
        "/api/v1/media/upload",
        files={"file": ("rate_card.pdf", b"%PDF-rates", "application/pdf")},
        data={
            "title": "Vikram Rate Card",
            "media_type": "document",
            "visibility": "network",
            "contact_id": vikram_id,
        },
        headers=owner["headers"],
    )
    assert attach_res.status_code == 201

    # Before Ask My Network, Meera is on Map as connection with media_count == 2 and is_discovered == False
    map_before = await client.get(
        "/api/v1/map/contacts",
        params={"user_lat": 23.0128, "user_lng": 72.5118},
        headers=owner["headers"],
    )
    assert map_before.status_code == 200, map_before.text
    before_items = {it["full_name"]: it for it in map_before.json()["items"]}
    assert "Meera Kapoor" in before_items
    assert before_items["Meera Kapoor"]["source_type"] == "connection"
    assert before_items["Meera Kapoor"]["media_count"] == 2
    assert before_items["Meera Kapoor"]["is_discovered"] is False
    assert before_items["Meera Kapoor"]["latitude"] == pytest.approx(23.0155, rel=1e-4)
    assert before_items["Vikram Builders"]["media_count"] == 1

    # Ask My Network discovers Meera and records discovery in network_discoveries
    ask_res = await client.get(
        "/api/v1/network/ask",
        params={"q": "interior designer in Ahmedabad"},
        headers=owner["headers"],
    )
    assert ask_res.status_code == 200, ask_res.text
    ask_items = ask_res.json()["items"]
    assert len(ask_items) == 1
    assert ask_items[0]["contact_name"] == "Meera Kapoor"
    assert ask_items[0]["has_coordinates"] is True
    assert ask_items[0]["media_count"] == 2

    # Map now reflects Meera as discovered (is_discovered == True)
    map_after = await client.get(
        "/api/v1/map/contacts",
        params={"user_lat": 23.0128, "user_lng": 72.5118},
        headers=owner["headers"],
    )
    assert map_after.status_code == 200
    after_items = {it["full_name"]: it for it in map_after.json()["items"]}
    assert after_items["Meera Kapoor"]["is_discovered"] is True

    # Explore Meera's company profile & shared media from map click
    meera_explorer = await client.get(
        "/api/v1/media/explorer",
        params={"owner_user_id": meera["user"]["id"]},
        headers=owner["headers"],
    )
    assert meera_explorer.status_code == 200
    m_exp = meera_explorer.json()
    assert m_exp["profile"]["business_name"] == "Kapoor Interior Studio"
    assert m_exp["counts_by_type"] == {"document": 1, "image": 1, "video": 0, "other": 0}

    # Explore saved contact's attached media
    vikram_explorer = await client.get(
        "/api/v1/media/explorer",
        params={"contact_id": vikram_id},
        headers=owner["headers"],
    )
    assert vikram_explorer.status_code == 200
    v_exp = vikram_explorer.json()
    assert v_exp["profile"]["business_name"] == "Apex Structural Ltd"
    assert [it["title"] for it in v_exp["items"]] == ["Vikram Rate Card"]

    # Removing connection removes Meera from Map & revokes media explorer
    del_conn = await client.delete(
        f"/api/v1/connections/{meera['user']['id']}",
        headers=owner["headers"],
    )
    assert del_conn.status_code == 200

    map_removed = await client.get("/api/v1/map/contacts", headers=owner["headers"])
    assert map_removed.status_code == 200
    assert "Meera Kapoor" not in {it["full_name"] for it in map_removed.json()["items"]}

    revoked_exp = await client.get(
        "/api/v1/media/explorer",
        params={"owner_user_id": meera["user"]["id"]},
        headers=owner["headers"],
    )
    assert revoked_exp.status_code == 403
