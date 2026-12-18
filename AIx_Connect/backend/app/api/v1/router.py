from fastapi import APIRouter

from app.api.v1.auth import router as auth_router
from app.api.v1.contacts import router as contacts_router
from app.api.v1.dashboard import router as dashboard_router
from app.api.v1.map_leads import router as map_leads_router
from app.api.v1.scan_card import router as scan_card_router
from app.api.v1.shared_leads import router as shared_leads_router

api_router = APIRouter()
api_router.include_router(auth_router)
api_router.include_router(contacts_router)
api_router.include_router(dashboard_router)
api_router.include_router(map_leads_router)
api_router.include_router(scan_card_router)
api_router.include_router(shared_leads_router)
