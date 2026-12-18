import json
import logging
from typing import List, Optional

import httpx

from app.core.config import get_settings
from app.schemas.scan_card import ScanCardExtractResponse

logger = logging.getLogger("aix_connect.ai_parser")

CARD_PARSER_PROMPT_TEMPLATE = """You are an expert Business Card Information Extraction AI.
Analyze the following raw OCR text extracted from the front and (optional) back of a business/visiting card and return a single valid JSON object.

Rules:
1. Extract ONLY information actually present in the OCR text. Never invent, guess, or fabricate missing fields.
2. Combine front and back information intelligently and deduplicate phone numbers, emails, and websites.
3. Return empty string "" for missing string fields, and [] for missing phone_numbers.
4. Keep original formatting of phone numbers, names, and addresses where possible.
5. Return ONLY JSON matching this exact schema:
{{
  "full_name": "string",
  "company": "string",
  "designation": "string",
  "phone_numbers": ["string"],
  "email": "string",
  "website": "string",
  "address": "string",
  "other_info": "string"
}}

FRONT_OCR_TEXT:
{front_text}

BACK_OCR_TEXT:
{back_text}
"""


async def parse_with_gemini_api(
    front_lines: List[str],
    back_lines: List[str],
) -> Optional[ScanCardExtractResponse]:
    """Use the official Gemini API with structured JSON output when GEMINI_API_KEY is set."""
    settings = get_settings()
    api_key = settings.GEMINI_API_KEY.strip()
    if not api_key:
        return None

    front_text = "\n".join(front_lines).strip() or "(none)"
    back_text = "\n".join(back_lines).strip() or "(none)"
    prompt = CARD_PARSER_PROMPT_TEMPLATE.format(
        front_text=front_text,
        back_text=back_text,
    )

    url = (
        f"https://generativelanguage.googleapis.com/v1beta/models/"
        f"{settings.GEMINI_MODEL}:generateContent?key={api_key}"
    )
    payload = {
        "contents": [{"parts": [{"text": prompt}]}],
        "generationConfig": {
            "temperature": 0.1,
            "responseMimeType": "application/json",
        },
    }

    try:
        async with httpx.AsyncClient(timeout=15.0) as client:
            resp = await client.post(url, json=payload)
            resp.raise_for_status()
            data = resp.json()

        candidates = data.get("candidates") or []
        if not candidates:
            return None
        parts = (candidates[0].get("content") or {}).get("parts") or []
        if not parts:
            return None
        raw_json = parts[0].get("text", "").strip()
        parsed = json.loads(raw_json)
        if not isinstance(parsed, dict):
            return None

        phones = parsed.get("phone_numbers") or []
        if not isinstance(phones, list):
            phones = []

        return ScanCardExtractResponse(
            full_name=str(parsed.get("full_name") or "").strip(),
            company=str(parsed.get("company") or "").strip(),
            designation=str(parsed.get("designation") or "").strip(),
            phone_numbers=[str(p).strip() for p in phones if str(p).strip()],
            email=str(parsed.get("email") or "").strip().lower(),
            website=str(parsed.get("website") or "").strip(),
            address=str(parsed.get("address") or "").strip(),
            other_info=str(parsed.get("other_info") or "").strip(),
            raw_front_text="\n".join(front_lines),
            raw_back_text="\n".join(back_lines),
        )
    except Exception as exc:
        logger.warning("Gemini AI parser unavailable, falling back to local parser: %s", exc)
        return None
