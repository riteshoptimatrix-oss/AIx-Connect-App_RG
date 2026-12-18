from typing import Any, Dict, List

from motor.motor_asyncio import AsyncIOMotorDatabase
from pymongo import ASCENDING

DEFAULT_BUSINESS_CATEGORIES: List[Dict[str, Any]] = [
    {
        "slug": "real_estate",
        "name": "Real Estate",
        "keywords": ["property", "realtor", "broker", "housing", "commercial", "plots", "land"],
        "sort_order": 1,
    },
    {
        "slug": "construction",
        "name": "Construction",
        "keywords": ["builder", "contractor", "civil", "infrastructure", "cement", "engineering"],
        "sort_order": 2,
    },
    {
        "slug": "interior_design",
        "name": "Interior Design",
        "keywords": ["interior designer", "interiors", "decor", "furniture", "remodeling", "space design"],
        "sort_order": 3,
    },
    {
        "slug": "architecture",
        "name": "Architecture",
        "keywords": ["architect", "architectural", "urban design", "blueprint", "planning"],
        "sort_order": 4,
    },
    {
        "slug": "manufacturing",
        "name": "Manufacturing",
        "keywords": ["manufacturer", "factory", "production", "industrial", "machinery", "oem"],
        "sort_order": 5,
    },
    {
        "slug": "wholesale_distribution",
        "name": "Wholesale & Distribution",
        "keywords": ["wholesaler", "wholesale", "distributor", "supplier", "bulk", "dealer", "trader"],
        "sort_order": 6,
    },
    {
        "slug": "retail",
        "name": "Retail",
        "keywords": ["store", "shop", "merchant", "ecommerce", "consumer", "buyer", "showroom"],
        "sort_order": 7,
    },
    {
        "slug": "it_software",
        "name": "IT & Software",
        "keywords": ["it", "software", "tech", "developer", "saas", "ai", "cloud", "app", "web"],
        "sort_order": 8,
    },
    {
        "slug": "marketing_advertising",
        "name": "Marketing & Advertising",
        "keywords": ["marketing", "advertising", "digital marketing", "branding", "seo", "pr", "media"],
        "sort_order": 9,
    },
    {
        "slug": "finance_accounting",
        "name": "Finance & Accounting",
        "keywords": ["finance", "accounting", "ca", "chartered accountant", "tax", "audit", "investment"],
        "sort_order": 10,
    },
    {
        "slug": "legal_services",
        "name": "Legal Services",
        "keywords": ["legal", "lawyer", "advocate", "law firm", "attorney", "compliance", "corporate law"],
        "sort_order": 11,
    },
    {
        "slug": "healthcare",
        "name": "Healthcare",
        "keywords": ["medical", "clinic", "hospital", "pharma", "doctor", "diagnostics", "wellness"],
        "sort_order": 12,
    },
    {
        "slug": "education",
        "name": "Education",
        "keywords": ["school", "college", "training", "coaching", "edtech", "academy", "institute"],
        "sort_order": 13,
    },
    {
        "slug": "logistics_transportation",
        "name": "Logistics & Transportation",
        "keywords": ["logistics", "transport", "freight", "shipping", "courier", "warehouse", "supply chain"],
        "sort_order": 14,
    },
    {
        "slug": "hospitality",
        "name": "Hospitality",
        "keywords": ["hotel", "restaurant", "catering", "travel", "tourism", "banquet", "cafe"],
        "sort_order": 15,
    },
    {
        "slug": "professional_services",
        "name": "Professional Services",
        "keywords": ["consulting", "consultant", "advisory", "hr", "recruitment", "agency", "services"],
        "sort_order": 16,
    },
    {
        "slug": "other",
        "name": "Other",
        "keywords": ["general", "misc", "other"],
        "sort_order": 99,
    },
]


async def ensure_business_categories_seeded(db: AsyncIOMotorDatabase) -> None:
    """Seed scalable industry categories in MongoDB if not already present."""
    col = db["business_categories"]
    await col.create_index([("slug", ASCENDING)], unique=True, name="uq_business_cat_slug")
    await col.create_index([("sort_order", ASCENDING)], name="idx_business_cat_sort")

    for cat in DEFAULT_BUSINESS_CATEGORIES:
        await col.update_one(
            {"slug": cat["slug"]},
            {
                "$setOnInsert": {
                    "slug": cat["slug"],
                    "name": cat["name"],
                    "keywords": list(cat["keywords"]),
                    "sort_order": int(cat["sort_order"]),
                    "is_active": True,
                }
            },
            upsert=True,
        )
