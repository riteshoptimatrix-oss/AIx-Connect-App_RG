from collections import defaultdict
from datetime import datetime, timezone
import re
from typing import Any, Dict, List, Optional, Tuple

from bson import ObjectId
from fastapi import HTTPException, status
from motor.motor_asyncio import AsyncIOMotorDatabase
from pydantic import BaseModel, Field

from app.models.business_categories import DEFAULT_BUSINESS_CATEGORIES
from app.models.company_media import VISIBILITY_NETWORK
from app.models.connection import serialize_id
from app.models.contact import serialize_contact_document
from app.models.user import USER_TYPE_BUSINESS_OWNER, serialize_user_document
from app.schemas.auth import UserResponse
from app.services.location_service import extract_coords_from_text, extract_plot_and_area

_STOPWORDS = {
    "i",
    "me",
    "my",
    "mine",
    "we",
    "our",
    "you",
    "your",
    "a",
    "an",
    "the",
    "need",
    "want",
    "looking",
    "look",
    "search",
    "find",
    "show",
    "get",
    "give",
    "all",
    "any",
    "some",
    "for",
    "of",
    "to",
    "in",
    "at",
    "on",
    "near",
    "around",
    "within",
    "from",
    "with",
    "who",
    "is",
    "are",
    "that",
    "this",
    "and",
    "or",
    "please",
    "network",
    "contacts",
    "contact",
    "business",
    "businesses",
    "company",
    "companies",
    "firm",
    "firms",
    "service",
    "services",
    "provider",
    "providers",
    "agency",
    "agencies",
    "consultant",
    "consultants",
    "person",
    "people",
    "someone",
    "products",
    "product",
}

_SYNONYM_GROUPS: List[List[str]] = [
    ["interior design", "interior designer", "interior", "interiors", "decor", "furniture", "architecture"],
    ["architecture", "architect", "architects", "architectural", "blueprint", "interior design"],
    ["construction", "builder", "builders", "contractor", "contractors", "civil", "infrastructure"],
    ["real estate", "property", "properties", "realtor", "broker", "plots", "land", "commercial"],
    ["manufacturing", "manufacturer", "manufacturers", "factory", "factories", "industrial", "oem", "machinery"],
    ["wholesale & distribution", "wholesale", "wholesaler", "wholesalers", "distributor", "distributors", "supplier", "suppliers", "vendor", "vendors", "bulk", "dealer"],
    ["retail", "retailer", "retailers", "buyer", "buyers", "store", "shop", "showroom", "merchant", "ecommerce"],
    ["it & software", "it", "software", "tech", "technology", "developer", "developers", "saas", "ai", "cloud", "web", "app"],
    ["marketing & advertising", "marketing", "advertising", "digital marketing", "branding", "seo", "pr", "media"],
    ["finance & accounting", "finance", "financial", "accounting", "accountant", "ca", "tax", "audit", "investment"],
    ["legal services", "legal", "lawyer", "lawyers", "advocate", "attorney", "law", "compliance"],
    ["healthcare", "health", "medical", "clinic", "hospital", "pharma", "doctor", "wellness"],
    ["education", "school", "college", "training", "coaching", "institute", "academy", "edtech"],
    ["logistics & transportation", "logistics", "transport", "transportation", "freight", "shipping", "courier", "warehouse", "supply chain"],
    ["hospitality", "hotel", "hotels", "restaurant", "restaurants", "catering", "banquet", "cafe", "travel"],
    ["professional services", "consulting", "advisory", "hr", "recruitment", "staffing"],
]


class AskNetworkResultItem(BaseModel):
    """Directory match returned by Ask My Network (real DB data only)."""

    id: str
    source_type: str  # "connection" or "contact"
    user_id: Optional[str] = None
    connection_id: Optional[str] = None
    contact_name: str
    business_name: str = ""
    business_categories: List[str] = Field(default_factory=list)
    profession: str = ""
    mobile_number: str = ""
    additional_mobile_numbers: List[str] = Field(default_factory=list)
    business_address: str = ""
    location: str = ""
    website: str = ""
    email: str = ""
    google_maps_link: str = ""
    username: str = ""
    group_label: str = ""
    match_reasons: List[str] = Field(default_factory=list)
    score: int = 0
    latitude: Optional[float] = None
    longitude: Optional[float] = None
    has_coordinates: bool = False
    area: str = ""
    plot_no: str = ""
    media_count: int = 0
    # Compatibility fields for existing dashboard NetworkSearchResult
    name: str = ""
    category: str = ""


class AskNetworkResponse(BaseModel):
    query: str
    interpreted_location: Optional[str] = None
    interpreted_keywords: List[str] = Field(default_factory=list)
    total_count: int = 0
    items: List[AskNetworkResultItem] = Field(default_factory=list)


def _expand_token(token: str) -> List[str]:
    clean = token.strip().lower()
    if not clean:
        return []
    expanded: List[str] = [clean]
    if len(clean) > 4 and clean.endswith("ers"):
        expanded.append(clean[:-3])
        expanded.append(clean[:-1])
    elif len(clean) > 4 and clean.endswith("ies"):
        expanded.append(f"{clean[:-3]}y")
    elif len(clean) > 3 and clean.endswith("s") and not clean.endswith("ss"):
        expanded.append(clean[:-1])

    for group in _SYNONYM_GROUPS:
        if any(clean == term or (len(clean) >= 3 and clean in term.split()) for term in group):
            for term in group:
                if term not in expanded:
                    expanded.append(term)
    return expanded


def parse_network_query(raw_query: str) -> Tuple[Optional[str], List[List[str]]]:
    """
    Parse natural-language Ask My Network queries like:
      - 'I need an interior designer in Mumbai.'
      - 'Find construction companies in Pune.'
      - 'Looking for a wholesale supplier.'
    Returns `(location_hint, list_of_synonym_expanded_topic_groups)`.
    """
    normalized = re.sub(r"[^a-zA-Z0-9&\s\-]", " ", (raw_query or "").strip())
    normalized = " ".join(normalized.split())
    if not normalized:
        return None, []

    lowered = normalized.lower()
    location_hint: Optional[str] = None
    topic_portion = lowered

    loc_match = re.search(r"\b(?:in|at|near|around|from)\s+([a-z0-9\s\-]{2,40})$", lowered)
    if loc_match:
        candidate_loc = loc_match.group(1).strip()
        loc_words = [w for w in candidate_loc.split() if w not in _STOPWORDS]
        if loc_words and "network" not in candidate_loc.split():
            location_hint = " ".join(loc_words)
            topic_portion = lowered[: loc_match.start()].strip()

    # Check multi-word phrase synonyms before word splitting
    matched_phrases: List[List[str]] = []
    remaining_text = topic_portion
    for group in _SYNONYM_GROUPS:
        for phrase in sorted(group, key=len, reverse=True):
            if " " in phrase and re.search(rf"\b{re.escape(phrase)}\b", remaining_text):
                matched_phrases.append(list(dict.fromkeys([phrase, *group])))
                remaining_text = re.sub(
                    rf"\b{re.escape(phrase)}\b", " ", remaining_text
                ).strip()

    raw_words = [
        w.strip("-")
        for w in remaining_text.split()
        if w.strip("-") and w.strip("-") not in _STOPWORDS and len(w.strip("-")) >= 2
    ]

    topic_groups: List[List[str]] = list(matched_phrases)
    for word in raw_words:
        variants = _expand_token(word)
        if variants:
            topic_groups.append(variants)

    if not topic_groups and location_hint is None:
        # Fallback if all words happened to look like stopwords (e.g. "services" or "products")
        fallback_words = [w for w in lowered.split() if len(w) >= 2]
        for word in fallback_words:
            topic_groups.append(_expand_token(word))

    return location_hint, topic_groups


def _infer_categories_from_text(*parts: str) -> List[str]:
    blob = " ".join(p for p in parts if p).lower()
    if not blob:
        return []
    matched: List[str] = []
    for cat in DEFAULT_BUSINESS_CATEGORIES:
        cat_name = str(cat["name"])
        keywords = [cat_name.lower(), *[str(k).lower() for k in (cat.get("keywords") or [])]]
        if any(
            (len(kw) <= 3 and re.search(rf"\b{re.escape(kw)}\b", blob))
            or (len(kw) > 3 and kw in blob)
            for kw in keywords
        ):
            matched.append(cat_name)
    return matched[:3]


class NetworkDirectoryService:
    """Smart Ask My Network directory search strictly gated for completed Business Owners."""

    def __init__(self, db: AsyncIOMotorDatabase) -> None:
        self.db = db
        self.users = db["users"]
        self.connections = db["connections"]
        self.contacts = db["contacts"]

    @staticmethod
    def ensure_business_owner_access(user: UserResponse) -> None:
        if user.user_type != USER_TYPE_BUSINESS_OWNER or not user.business_profile_completed:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Ask My Network is only available for Business Owners who have completed their Business Profile setup.",
            )

    @staticmethod
    def _contains_term(haystack: str, term: str) -> bool:
        if not haystack or not term:
            return False
        t = term.strip().lower()
        if len(t) <= 2:
            return bool(re.search(rf"\b{re.escape(t)}\b", haystack))
        return t in haystack

    def _score_candidate(
        self,
        item: AskNetworkResultItem,
        *,
        location_hint: Optional[str],
        topic_groups: List[List[str]],
        filter_by: str,
    ) -> Tuple[bool, int, List[str]]:
        categories_text = " ".join(item.business_categories).lower()
        business_text = item.business_name.lower()
        profession_text = item.profession.lower()
        location_text = f"{item.business_address} {item.location}".lower()
        group_text = f"{item.group_label} {item.username}".lower()
        name_text = item.contact_name.lower()
        website_email_text = f"{item.website} {item.email}".lower()
        all_text = " ".join(
            [
                categories_text,
                business_text,
                profession_text,
                location_text,
                group_text,
                name_text,
                website_email_text,
            ]
        )

        reasons: List[str] = []
        score = 0

        # Location filtering/scoring if natural language specified "in <city/area>"
        if location_hint:
            loc_tokens = [w for w in location_hint.split() if len(w) >= 2]
            if not any(self._contains_term(location_text, tok) for tok in loc_tokens):
                return False, 0, []
            score += 35
            reasons.append(f"Location: {location_hint.title()}")

        if filter_by == "location" and topic_groups:
            matched_all = True
            for variants in topic_groups:
                if any(self._contains_term(location_text, v) for v in variants):
                    score += 30
                else:
                    matched_all = False
            if not matched_all:
                return False, 0, []
            reasons.append("Matched location")
            return True, score, reasons

        if filter_by == "group" and topic_groups:
            matched_group = False
            for variants in topic_groups:
                if any(
                    self._contains_term(group_text, v)
                    or self._contains_term(location_text, v)
                    for v in variants
                ):
                    score += 30
                    matched_group = True
            if not matched_group:
                return False, 0, []
            reasons.append("Matched group")
            return True, score, reasons

        # Require matching topic intent when topic keywords exist
        if topic_groups:
            matched_groups = 0
            for variants in topic_groups:
                group_hit = False
                if any(self._contains_term(categories_text, v) for v in variants):
                    score += 45
                    group_hit = True
                    if "Category match" not in reasons:
                        reasons.append("Category match")
                if any(self._contains_term(business_text, v) for v in variants):
                    score += 35
                    group_hit = True
                    if "Business match" not in reasons:
                        reasons.append("Business match")
                if any(self._contains_term(profession_text, v) for v in variants):
                    score += 30
                    group_hit = True
                    if "Profession match" not in reasons:
                        reasons.append("Profession match")
                if any(self._contains_term(location_text, v) for v in variants):
                    score += 20
                    group_hit = True
                    if "Location match" not in reasons:
                        reasons.append("Location match")
                if any(self._contains_term(group_text, v) for v in variants):
                    score += 20
                    group_hit = True
                    if "Group match" not in reasons:
                        reasons.append("Group match")
                if any(self._contains_term(name_text, v) for v in variants):
                    score += 18
                    group_hit = True
                if any(self._contains_term(website_email_text, v) for v in variants):
                    score += 12
                    group_hit = True
                if not group_hit and any(self._contains_term(all_text, v) for v in variants):
                    score += 10
                    group_hit = True
                if group_hit:
                    matched_groups += 1

            if matched_groups == 0:
                return False, 0, []
            if matched_groups == len(topic_groups):
                score += 25

        if score == 0:
            return False, 0, []

        if item.source_type == "connection":
            score += 5
        return True, score, reasons[:3]

    async def ask_my_network(
        self,
        *,
        current_user: UserResponse,
        query: str,
        filter_by: str = "all",
        limit: int = 30,
    ) -> AskNetworkResponse:
        self.ensure_business_owner_access(current_user)

        cleaned_query = " ".join((query or "").strip().split())
        if not cleaned_query:
            return AskNetworkResponse(query="", total_count=0, items=[])

        location_hint, topic_groups = parse_network_query(cleaned_query)
        interpreted_keywords = [grp[0] for grp in topic_groups if grp]

        candidates: List[AskNetworkResultItem] = []
        seen_emails: set[str] = set()

        # 1. Connected Business Owners (ACCEPTED mutual connections ONLY -> strict access control)
        conn_id_by_other: Dict[str, str] = {}
        async for conn_doc in self.connections.find(
            {"$or": [{"user_one_id": current_user.id}, {"user_two_id": current_user.id}]}
        ):
            other_id = (
                conn_doc["user_two_id"]
                if conn_doc["user_one_id"] == current_user.id
                else conn_doc["user_one_id"]
            )
            conn_id_by_other[str(other_id)] = serialize_id(conn_doc["_id"])

        connected_oids: List[ObjectId] = []
        for uid_str in conn_id_by_other:
            try:
                connected_oids.append(ObjectId(uid_str))
            except Exception:
                continue

        if connected_oids:
            shared_media_counts: Dict[str, int] = defaultdict(int)
            async for mdoc in self.db["company_media"].find(
                {
                    "owner_user_id": {"$in": list(conn_id_by_other.keys())},
                    "contact_id": None,
                    "visibility": VISIBILITY_NETWORK,
                },
                {"owner_user_id": 1},
            ):
                shared_media_counts[str(mdoc["owner_user_id"])] += 1

            cursor = self.users.find(
                {
                    "_id": {"$in": connected_oids},
                    "is_active": True,
                    "user_type": USER_TYPE_BUSINESS_OWNER,
                    "business_profile_completed": True,
                }
            )
            async for udoc in cursor:
                s = serialize_user_document(udoc)
                bp = s.get("business_profile") or {}
                cats = list(bp.get("business_categories") or [])
                contact_name = str(bp.get("full_name") or s["full_name"]).strip()
                business_name = str(bp.get("business_name") or s.get("company") or "").strip()
                address = str(bp.get("business_address") or "").strip()
                area, plot_no = extract_plot_and_area(
                    address=address,
                    existing_area=str(bp.get("area") or ""),
                    existing_plot_no=str(bp.get("plot_no") or ""),
                )
                loc_display = " • ".join([p for p in [plot_no, area] if p]) or address
                email_val = str(bp.get("email_address") or s.get("email") or "").strip().lower()
                if email_val:
                    seen_emails.add(email_val)

                maps_link = str(bp.get("google_maps_link") or "").strip()
                lat_val = bp.get("latitude")
                lng_val = bp.get("longitude")
                if (lat_val is None or lng_val is None) and maps_link:
                    c_pair = extract_coords_from_text(maps_link)
                    if c_pair is not None:
                        lat_val, lng_val = c_pair
                has_coords = isinstance(lat_val, (int, float)) and isinstance(lng_val, (int, float))

                profession = str(s.get("headline") or "").strip() or " • ".join(cats[:2])
                candidates.append(
                    AskNetworkResultItem(
                        id=s["id"],
                        source_type="connection",
                        user_id=s["id"],
                        connection_id=conn_id_by_other.get(s["id"]),
                        contact_name=contact_name,
                        business_name=business_name,
                        business_categories=cats,
                        profession=profession,
                        mobile_number=str(bp.get("mobile_number") or "").strip(),
                        additional_mobile_numbers=list(bp.get("additional_mobile_numbers") or []),
                        business_address=address,
                        location=loc_display,
                        website=str(bp.get("website") or "").strip(),
                        email=email_val,
                        google_maps_link=maps_link,
                        username=str(s.get("username") or ""),
                        group_label="Connected Network",
                        latitude=float(lat_val) if has_coords else None,
                        longitude=float(lng_val) if has_coords else None,
                        has_coordinates=has_coords,
                        area=area,
                        plot_no=plot_no,
                        media_count=shared_media_counts.get(s["id"], 0),
                        name=contact_name,
                        category=cats[0] if cats else "",
                    )
                )

        # 2. User's own saved/scanned/imported contacts (scoped strictly by user_id)
        contact_media_counts: Dict[str, int] = defaultdict(int)
        async for mdoc in self.db["company_media"].find(
            {"owner_user_id": current_user.id, "contact_id": {"$ne": None}},
            {"contact_id": 1},
        ):
            cid_str = str(mdoc.get("contact_id") or "").strip()
            if cid_str:
                contact_media_counts[cid_str] += 1

        async for cdoc in self.contacts.find({"user_id": current_user.id}):
            c = serialize_contact_document(cdoc)
            c_email = str(c.get("email") or "").strip().lower()
            if c_email and c_email in seen_emails:
                continue

            area, plot_no = extract_plot_and_area(
                address=str(c.get("address") or ""),
                existing_area=str(c.get("area") or ""),
                existing_plot_no=str(c.get("plot_no") or ""),
            )
            loc_display = " • ".join([p for p in [plot_no, area] if p]) or str(
                c.get("address") or ""
            ).strip()
            phones = list(c.get("phone_numbers") or [])
            inferred_cats = _infer_categories_from_text(
                c.get("designation", ""),
                c.get("company", ""),
                c.get("other_info", ""),
            )
            group_parts = [p for p in [area, plot_no, "Saved Contacts"] if p]
            raw_lat = c.get("latitude")
            raw_lng = c.get("longitude")
            has_c = isinstance(raw_lat, (int, float)) and isinstance(raw_lng, (int, float))

            candidates.append(
                AskNetworkResultItem(
                    id=c["id"],
                    source_type="contact",
                    contact_name=str(c.get("full_name") or "").strip(),
                    business_name=str(c.get("company") or "").strip(),
                    business_categories=inferred_cats,
                    profession=str(c.get("designation") or c.get("other_info") or "").strip(),
                    mobile_number=phones[0] if phones else "",
                    additional_mobile_numbers=phones[1:] if len(phones) > 1 else [],
                    business_address=str(c.get("address") or "").strip(),
                    location=loc_display,
                    website=str(c.get("website") or "").strip(),
                    email=c_email,
                    google_maps_link=str(c.get("map_url") or "").strip(),
                    group_label=" • ".join(group_parts),
                    latitude=float(raw_lat) if has_c else None,
                    longitude=float(raw_lng) if has_c else None,
                    has_coordinates=has_c,
                    area=area,
                    plot_no=plot_no,
                    media_count=contact_media_counts.get(c["id"], 0),
                    name=str(c.get("full_name") or "").strip(),
                    category=inferred_cats[0] if inferred_cats else str(c.get("designation") or ""),
                )
            )

        ranked: List[AskNetworkResultItem] = []
        for item in candidates:
            ok, score, reasons = self._score_candidate(
                item,
                location_hint=location_hint,
                topic_groups=topic_groups,
                filter_by=(filter_by or "all").strip().lower(),
            )
            if ok:
                ranked.append(
                    item.model_copy(update={"score": score, "match_reasons": reasons})
                )

        ranked.sort(
            key=lambda it: (
                -it.score,
                it.source_type != "connection",
                it.contact_name.lower(),
            )
        )
        sliced = ranked[:limit]
        now = datetime.now(timezone.utc)
        for item in sliced:
            target_id = item.user_id if item.user_id else item.id
            await self.db["network_discoveries"].update_one(
                {"user_id": current_user.id, "target_id": target_id},
                {
                    "$set": {
                        "target_type": item.source_type,
                        "last_query": cleaned_query,
                        "discovered_at": now,
                    }
                },
                upsert=True,
            )

        return AskNetworkResponse(
            query=cleaned_query,
            interpreted_location=location_hint,
            interpreted_keywords=interpreted_keywords,
            total_count=len(ranked),
            items=sliced,
        )
