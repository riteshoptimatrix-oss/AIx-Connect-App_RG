import csv
from datetime import datetime, timezone
import io
import logging
import re
from typing import Any, Dict, List, Optional, Tuple

from motor.motor_asyncio import AsyncIOMotorDatabase
from openpyxl import Workbook, load_workbook
from pydantic import BaseModel, Field
from pymongo import DESCENDING

from app.core.upload_security import sanitize_spreadsheet_cell
from app.models.contact import (
    LEAD_SOURCE_CSV_IMPORT,
    build_lead_share_url,
    new_contact_document,
    serialize_contact_document,
)
from app.schemas.scan_card import ScannedContactResponse
from app.services.location_service import extract_plot_and_area

logger = logging.getLogger("aix_connect.contact_io")

_HEADER_ALIASES: Dict[str, str] = {
    "full_name": "full_name",
    "fullname": "full_name",
    "name": "full_name",
    "contact_name": "full_name",
    "person_name": "full_name",
    "company": "company",
    "company_name": "company",
    "organization": "company",
    "organisation": "company",
    "business": "company",
    "designation": "designation",
    "job_title": "designation",
    "title": "designation",
    "role": "designation",
    "position": "designation",
    "phone_numbers": "phone_numbers",
    "phone_number": "phone_numbers",
    "phone": "phone_numbers",
    "phones": "phone_numbers",
    "mobile": "phone_numbers",
    "mobile_number": "phone_numbers",
    "contact_number": "phone_numbers",
    "email": "email",
    "email_address": "email",
    "mail": "email",
    "website": "website",
    "web": "website",
    "url": "website",
    "address": "address",
    "complete_address": "address",
    "full_address": "address",
    "location": "address",
    "area": "area",
    "locality": "area",
    "plot_no": "plot_no",
    "plot": "plot_no",
    "plot_number": "plot_no",
    "other_info": "other_info",
    "notes": "other_info",
    "note": "other_info",
    "remarks": "other_info",
}

_EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")


class ImportContactsResponse(BaseModel):
    """Summary returned after importing contacts from CSV or Excel."""

    imported_count: int = 0
    skipped_count: int = 0
    error_count: int = 0
    errors: List[str] = Field(default_factory=list)
    items: List[ScannedContactResponse] = Field(default_factory=list)


def _normalize_header(raw_header: Any) -> str:
    cleaned = re.sub(r"[^a-z0-9]+", "_", str(raw_header or "").strip().lower()).strip("_")
    return _HEADER_ALIASES.get(cleaned, "")


def _split_phones(raw_value: Any) -> List[str]:
    if raw_value is None:
        return []
    text = str(raw_value).strip()
    if not text:
        return []
    parts = re.split(r"[,;/|\n]+", text)
    seen: set[str] = set()
    unique: List[str] = []
    for part in parts:
        cleaned = " ".join(part.split()).strip()
        if not cleaned:
            continue
        digits = "".join(ch for ch in cleaned if ch.isdigit())
        key = digits if len(digits) >= 7 else cleaned.lower()
        if key not in seen:
            seen.add(key)
            unique.append(cleaned)
    return unique[:10]


def _parse_csv_rows(content: bytes) -> List[Dict[str, str]]:
    decoded = content.decode("utf-8-sig", errors="replace")
    reader = csv.reader(io.StringIO(decoded))
    raw_rows = list(reader)
    return _rows_to_dicts(raw_rows)


def _parse_xlsx_rows(content: bytes) -> List[Dict[str, str]]:
    wb = load_workbook(filename=io.BytesIO(content), read_only=True, data_only=True)
    try:
        ws = wb.active
        raw_rows = [list(row) for row in ws.iter_rows(values_only=True)]
    finally:
        wb.close()
    return _rows_to_dicts(raw_rows)


def _rows_to_dicts(raw_rows: List[List[Any]]) -> List[Dict[str, str]]:
    if not raw_rows:
        return []

    header_row_idx: Optional[int] = None
    mapped_headers: List[str] = []
    for idx, row in enumerate(raw_rows[:10]):
        normalized = [_normalize_header(cell) for cell in row]
        if any(normalized):
            header_row_idx = idx
            mapped_headers = normalized
            break

    if header_row_idx is None:
        return []

    records: List[Dict[str, str]] = []
    for row in raw_rows[header_row_idx + 1 :]:
        if not any(cell is not None and str(cell).strip() for cell in row):
            continue
        item: Dict[str, str] = {}
        for col_idx, field_name in enumerate(mapped_headers):
            if not field_name or col_idx >= len(row):
                continue
            val = row[col_idx]
            if val is None:
                continue
            text = str(val).strip()
            if not text:
                continue
            if field_name in item and item[field_name]:
                if field_name == "phone_numbers":
                    item[field_name] = f"{item[field_name]}, {text}"
            else:
                item[field_name] = text
        if item:
            records.append(item)
    return records


async def import_contacts_from_bytes(
    db: AsyncIOMotorDatabase,
    *,
    user_id: str,
    filename: str,
    content: bytes,
    skip_duplicates: bool = True,
) -> ImportContactsResponse:
    """Parse CSV or XLSX bytes and insert user-owned contacts into MongoDB."""
    lower_name = (filename or "").strip().lower()
    if lower_name.endswith(".csv"):
        parsed_rows = _parse_csv_rows(content)
    elif lower_name.endswith((".xlsx", ".xlsm")):
        parsed_rows = _parse_xlsx_rows(content)
    else:
        raise ValueError("Only .csv and .xlsx files are supported.")

    contacts = db["contacts"]
    existing_keys: set[Tuple[str, str]] = set()
    if skip_duplicates:
        async for doc in contacts.find(
            {"user_id": user_id},
            {"full_name": 1, "email": 1, "phone_numbers": 1},
        ):
            name_key = str(doc.get("full_name") or "").strip().lower()
            email_key = str(doc.get("email") or "").strip().lower()
            phones = doc.get("phone_numbers") or []
            phone_key = (
                "".join(ch for ch in str(phones[0]) if ch.isdigit())
                if phones
                else ""
            )
            if name_key and email_key:
                existing_keys.add((name_key, f"e:{email_key}"))
            if name_key and phone_key:
                existing_keys.add((name_key, f"p:{phone_key}"))

    imported_items: List[ScannedContactResponse] = []
    errors: List[str] = []
    skipped_count = 0

    for idx, row in enumerate(parsed_rows, start=2):
        full_name = " ".join((row.get("full_name") or "").split()).strip()
        company = " ".join((row.get("company") or "").split()).strip()
        if not full_name and company:
            full_name = company
        if not full_name:
            errors.append(f"Row {idx}: Missing Full Name / Company.")
            continue

        email = (row.get("email") or "").strip().lower()
        if email and not _EMAIL_RE.match(email):
            errors.append(f"Row {idx}: Invalid email '{email}'.")
            continue

        phones = _split_phones(row.get("phone_numbers"))
        primary_digits = (
            "".join(ch for ch in phones[0] if ch.isdigit()) if phones else ""
        )
        name_lower = full_name.lower()

        if skip_duplicates:
            is_dup = (
                (email and (name_lower, f"e:{email}") in existing_keys)
                or (
                    primary_digits
                    and (name_lower, f"p:{primary_digits}") in existing_keys
                )
            )
            if is_dup:
                skipped_count += 1
                continue

        address = (row.get("address") or "").strip()
        area, plot_no = extract_plot_and_area(
            address=address,
            existing_area=(row.get("area") or "").strip(),
            existing_plot_no=(row.get("plot_no") or "").strip(),
        )

        doc = new_contact_document(
            user_id=user_id,
            full_name=full_name[:120],
            company=company[:150],
            designation=(row.get("designation") or "")[:150],
            phone_numbers=phones,
            email=email[:254],
            website=(row.get("website") or "")[:255],
            address=address[:500],
            other_info=(row.get("other_info") or "")[:1000],
            area=area[:150],
            plot_no=plot_no[:80],
            is_scanned_card=False,
            lead_source=LEAD_SOURCE_CSV_IMPORT,
        )
        doc["created_at"] = datetime.now(timezone.utc)
        doc["updated_at"] = datetime.now(timezone.utc)

        result = await contacts.insert_one(doc)
        doc["_id"] = result.inserted_id
        imported_items.append(ScannedContactResponse(**serialize_contact_document(doc)))

        if email:
            existing_keys.add((name_lower, f"e:{email}"))
        if primary_digits:
            existing_keys.add((name_lower, f"p:{primary_digits}"))

    return ImportContactsResponse(
        imported_count=len(imported_items),
        skipped_count=skipped_count,
        error_count=len(errors),
        errors=errors[:20],
        items=imported_items,
    )


async def export_contacts_bytes(
    db: AsyncIOMotorDatabase,
    *,
    user_id: str,
    export_format: str = "csv",
) -> Tuple[bytes, str, str]:
    """Export all contacts owned by `user_id` to CSV or XLSX bytes."""
    fmt = (export_format or "csv").strip().lower()
    if fmt not in {"csv", "xlsx"}:
        raise ValueError("Export format must be 'csv' or 'xlsx'.")

    headers = [
        "Full Name",
        "Company",
        "Designation",
        "Phone Numbers",
        "Email",
        "Website",
        "Address",
        "Area",
        "Plot No",
        "Notes",
        "Latitude",
        "Longitude",
        "Google Maps URL",
        "Share URL",
    ]

    rows: List[List[Any]] = []
    cursor = db["contacts"].find({"user_id": user_id}).sort("created_at", DESCENDING)
    async for doc in cursor:
        s = serialize_contact_document(doc)
        token = str(s.get("share_token") or "")
        rows.append(
            [
                sanitize_spreadsheet_cell(s["full_name"]),
                sanitize_spreadsheet_cell(s["company"]),
                sanitize_spreadsheet_cell(s["designation"]),
                sanitize_spreadsheet_cell(", ".join(s["phone_numbers"])),
                sanitize_spreadsheet_cell(s["email"]),
                sanitize_spreadsheet_cell(s["website"]),
                sanitize_spreadsheet_cell(s["address"]),
                sanitize_spreadsheet_cell(s["area"]),
                sanitize_spreadsheet_cell(s["plot_no"]),
                sanitize_spreadsheet_cell(s["other_info"]),
                s["latitude"] if s["latitude"] is not None else "",
                s["longitude"] if s["longitude"] is not None else "",
                sanitize_spreadsheet_cell(s["map_url"]),
                sanitize_spreadsheet_cell(build_lead_share_url(token)),
            ]
        )

    if fmt == "csv":
        buf = io.StringIO()
        writer = csv.writer(buf)
        writer.writerow(headers)
        writer.writerows(rows)
        return (
            buf.getvalue().encode("utf-8-sig"),
            "text/csv; charset=utf-8",
            "aix_connect_contacts.csv",
        )

    wb = Workbook()
    ws = wb.active
    ws.title = "Contacts"
    ws.append(headers)
    for row in rows:
        ws.append(row)
    out = io.BytesIO()
    wb.save(out)
    return (
        out.getvalue(),
        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "aix_connect_contacts.xlsx",
    )
