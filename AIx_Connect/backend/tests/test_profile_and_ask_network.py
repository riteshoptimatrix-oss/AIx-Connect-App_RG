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


@pytest.mark.asyncio
async def test_business_categories_and_explorer_user_type_persistence(client):
    cat_res = await client.get("/api/v1/profile/business-categories")
    assert cat_res.status_code == 200
    names = [item["name"] for item in cat_res.json()["items"]]
    for expected in ("Real Estate", "Construction", "Interior Design", "IT & Software", "Other"):
        assert expected in names

    auth = await _register_and_auth(client, "Explorer User", "explorer@example.com")
    headers = auth["headers"]
    assert auth["user"]["user_type"] is None
    assert auth["user"]["business_profile_completed"] is False

    # Invalid user_type fails cleanly
    bad_res = await client.put(
        "/api/v1/profile/user-type",
        json={"user_type": "admin"},
        headers=headers,
    )
    assert bad_res.status_code == 422

    # Selecting explorer persists across session
    res = await client.put(
        "/api/v1/profile/user-type",
        json={"user_type": "explorer"},
        headers=headers,
    )
    assert res.status_code == 200
    body = res.json()
    assert body["user_type"] == "explorer"
    assert body["business_profile_completed"] is False

    me_res = await client.get("/api/v1/auth/me", headers=headers)
    assert me_res.status_code == 200
    assert me_res.json()["user_type"] == "explorer"


@pytest.mark.asyncio
async def test_business_owner_profile_validation_save_and_update(client):
    auth = await _register_and_auth(client, "Owner One", "owner1@example.com")
    headers = auth["headers"]

    # Choose Business Owner -> still incomplete until form submitted
    type_res = await client.put(
        "/api/v1/profile/user-type",
        json={"user_type": "business_owner"},
        headers=headers,
    )
    assert type_res.status_code == 200
    assert type_res.json()["user_type"] == "business_owner"
    assert type_res.json()["business_profile_completed"] is False

    # Invalid Google Maps URL or missing categories rejected
    invalid_res = await client.put(
        "/api/v1/profile/business",
        json={
            "full_name": "Owner One",
            "business_name": "Studio Alpha",
            "mobile_number": "9876543210",
            "additional_mobile_numbers": [],
            "business_address": "Bandra West, Mumbai",
            "google_maps_link": "https://example.com/not-a-map",
            "business_categories": [],
        },
        headers=headers,
    )
    assert invalid_res.status_code == 422

    # Valid save
    save_res = await client.put(
        "/api/v1/profile/business",
        json={
            "full_name": "Owner One",
            "business_name": "Studio Alpha Designs",
            "mobile_number": "+91 9876543210",
            "additional_mobile_numbers": ["+91 9123456789", "+91 9123456789"],
            "business_address": "Plot 14, Bandra West, Mumbai",
            "website": "studioalpha.in",
            "email_address": "contact@studioalpha.in",
            "google_maps_link": "https://maps.google.com/?q=19.0596,72.8295",
            "business_categories": ["Interior Design", "Architecture"],
        },
        headers=headers,
    )
    assert save_res.status_code == 200
    saved = save_res.json()
    assert saved["user_type"] == "business_owner"
    assert saved["business_profile_completed"] is True
    assert saved["business_profile"]["business_name"] == "Studio Alpha Designs"
    assert saved["business_profile"]["website"] == "https://studioalpha.in"
    assert saved["business_profile"]["additional_mobile_numbers"] == ["+91 9123456789"]
    assert saved["business_profile"]["business_categories"] == [
        "Interior Design",
        "Architecture",
    ]

    # Edit / update later persists cleanly
    edit_res = await client.put(
        "/api/v1/profile/business",
        json={
            "full_name": "Owner One Updated",
            "business_name": "Studio Alpha Interiors Pvt Ltd",
            "mobile_number": "+91 9876543210",
            "additional_mobile_numbers": ["+91 9988776655"],
            "business_address": "Bandra West, Mumbai 400050",
            "website": "https://studioalpha.in",
            "email_address": "hello@studioalpha.in",
            "google_maps_link": "https://maps.app.goo.gl/xyz123",
            "business_categories": ["Interior Design"],
        },
        headers=headers,
    )
    assert edit_res.status_code == 200
    assert (
        edit_res.json()["business_profile"]["business_name"]
        == "Studio Alpha Interiors Pvt Ltd"
    )


@pytest.mark.asyncio
async def test_ask_my_network_gating_access_control_and_smart_search(client):
    explorer = await _register_and_auth(client, "Explorer Sam", "exp_sam@example.com")
    await client.put(
        "/api/v1/profile/user-type",
        json={"user_type": "explorer"},
        headers=explorer["headers"],
    )
    # Explorer blocked from Ask My Network (403)
    exp_ask = await client.get("/api/v1/network/ask?q=interior", headers=explorer["headers"])
    assert exp_ask.status_code == 403
    exp_search = await client.get("/api/v1/network/search?q=interior", headers=explorer["headers"])
    assert exp_search.status_code == 403

    # Incomplete Business Owner also blocked (403)
    owner = await _register_and_auth(client, "Ritesh Business", "ritesh_biz@example.com")
    await client.put(
        "/api/v1/profile/user-type",
        json={"user_type": "business_owner"},
        headers=owner["headers"],
    )
    inc_ask = await client.get("/api/v1/network/ask?q=interior", headers=owner["headers"])
    assert inc_ask.status_code == 403

    # Complete owner's Business Profile -> unlocks Ask My Network
    await client.put(
        "/api/v1/profile/business",
        json={
            "full_name": "Ritesh Business",
            "business_name": "OptiTech Labs",
            "mobile_number": "9898011223",
            "additional_mobile_numbers": [],
            "business_address": "SG Highway, Ahmedabad",
            "google_maps_link": "https://maps.google.com/?q=23.0225,72.5714",
            "business_categories": ["IT & Software"],
        },
        headers=owner["headers"],
    )

    # Create peer Business Owners:
    # 1) Mumbai Interior Designer -> CONNECTED
    # 2) Pune Construction Builder -> CONNECTED
    # 3) Delhi Wholesale Supplier -> UNCONNECTED (must NOT appear!)
    p1 = await _register_and_auth(client, "Meera Kapoor", "meera_int@example.com")
    await client.put(
        "/api/v1/profile/business",
        json={
            "full_name": "Meera Kapoor",
            "business_name": "Kapoor Interior Studio",
            "mobile_number": "9820011223",
            "additional_mobile_numbers": ["9820099887"],
            "business_address": "Lower Parel, Mumbai",
            "website": "https://kapoorinteriors.in",
            "email_address": "meera@kapoorinteriors.in",
            "google_maps_link": "https://maps.google.com/?q=19.002,72.830",
            "business_categories": ["Interior Design"],
        },
        headers=p1["headers"],
    )
    req1 = await client.post(
        "/api/v1/connections/requests",
        json={"receiver_id": p1["user"]["id"]},
        headers=owner["headers"],
    )
    await client.post(
        f"/api/v1/connections/requests/{req1.json()['request_id']}/accept",
        headers=p1["headers"],
    )

    p2 = await _register_and_auth(client, "Vikram Joshi", "vikram_build@example.com")
    await client.put(
        "/api/v1/profile/business",
        json={
            "full_name": "Vikram Joshi",
            "business_name": "Joshi Infra Builders",
            "mobile_number": "9823011223",
            "additional_mobile_numbers": [],
            "business_address": "Kothrud, Pune",
            "google_maps_link": "https://maps.google.com/?q=18.507,73.807",
            "business_categories": ["Construction", "Real Estate"],
        },
        headers=p2["headers"],
    )
    req2 = await client.post(
        "/api/v1/connections/requests",
        json={"receiver_id": p2["user"]["id"]},
        headers=owner["headers"],
    )
    await client.post(
        f"/api/v1/connections/requests/{req2.json()['request_id']}/accept",
        headers=p2["headers"],
    )

    p3 = await _register_and_auth(client, "Hidden Wholesaler", "hidden_ws@example.com")
    await client.put(
        "/api/v1/profile/business",
        json={
            "full_name": "Hidden Wholesaler",
            "business_name": "Delhi Bulk Wholesale Traders",
            "mobile_number": "9811011223",
            "additional_mobile_numbers": [],
            "business_address": "Sadar Bazar, Delhi",
            "google_maps_link": "https://maps.google.com/?q=28.65,77.21",
            "business_categories": ["Wholesale & Distribution"],
        },
        headers=p3["headers"],
    )

    # Save a manual contact under owner (IT company in owner's contacts) & a private contact under explorer
    await client.post(
        "/api/v1/contacts",
        json={
            "full_name": "Karan Shah",
            "company": "Nexus Retail & Wholesale Buyers",
            "designation": "Wholesale Supplier",
            "phone_numbers": ["9898112233"],
            "address": "Naroda GIDC, Plot 12, Ahmedabad",
            "area": "Naroda GIDC",
            "plot_no": "Plot 12",
            "map_url": "https://maps.google.com/?q=23.07,72.66",
            "is_scanned_card": False,
        },
        headers=owner["headers"],
    )
    await client.post(
        "/api/v1/contacts",
        json={
            "full_name": "Explorer Private Contact",
            "company": "Secret Interior Firm Mumbai",
            "designation": "Interior Designer",
            "phone_numbers": ["9999999999"],
            "address": "Mumbai",
            "is_scanned_card": False,
        },
        headers=explorer["headers"],
    )

    # 1) "I need an interior designer in Mumbai." -> finds ONLY Meera (NOT Explorer Private Contact!)
    q1 = await client.get(
        "/api/v1/network/ask",
        params={"q": "I need an interior designer in Mumbai."},
        headers=owner["headers"],
    )
    assert q1.status_code == 200
    items1 = q1.json()["items"]
    assert len(items1) == 1
    assert items1[0]["contact_name"] == "Meera Kapoor"
    assert items1[0]["business_name"] == "Kapoor Interior Studio"
    assert items1[0]["google_maps_link"] == "https://maps.google.com/?q=19.002,72.830"
    assert items1[0]["website"] == "https://kapoorinteriors.in"

    # 2) "Find construction companies in Pune." -> finds Vikram
    q2 = await client.get(
        "/api/v1/network/ask",
        params={"q": "Find construction companies in Pune."},
        headers=owner["headers"],
    )
    assert q2.status_code == 200
    assert [i["contact_name"] for i in q2.json()["items"]] == ["Vikram Joshi"]

    # 3) "Looking for a wholesale supplier." -> finds Karan (saved contact), NOT Hidden Wholesaler!
    q3 = await client.get(
        "/api/v1/network/ask",
        params={"q": "Looking for a wholesale supplier."},
        headers=owner["headers"],
    )
    assert q3.status_code == 200
    names3 = [i["contact_name"] for i in q3.json()["items"]]
    assert "Karan Shah" in names3
    assert "Hidden Wholesaler" not in names3

    # 4) Group search ("Naroda GIDC") -> finds Karan Shah
    q4 = await client.get(
        "/api/v1/network/ask",
        params={"q": "Naroda GIDC"},
        headers=owner["headers"],
    )
    assert q4.status_code == 200
    assert [i["contact_name"] for i in q4.json()["items"]] == ["Karan Shah"]

    # 5) Removing connection revokes access from Ask My Network immediately
    del_res = await client.delete(
        f"/api/v1/connections/{p1['user']['id']}",
        headers=owner["headers"],
    )
    assert del_res.status_code == 200
    q5 = await client.get(
        "/api/v1/network/ask",
        params={"q": "interior designer in Mumbai"},
        headers=owner["headers"],
    )
    assert q5.status_code == 200
    assert q5.json()["items"] == []
