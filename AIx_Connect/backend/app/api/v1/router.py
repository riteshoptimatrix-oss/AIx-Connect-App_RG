from fastapi import APIRouter

from app.api.v1.admin import router as admin_router
from app.api.v1.auth import router as auth_router
from app.api.v1.chat import router as chat_router
from app.api.v1.company_media import router as company_media_router
from app.api.v1.connections import router as connections_router
from app.api.v1.contacts import router as contacts_router
from app.api.v1.dashboard import router as dashboard_router
from app.api.v1.easyadserver import router as easyadserver_router
from app.api.v1.events import router as events_router
from app.api.v1.leadfinder import router as leadfinder_router
from app.api.v1.map_leads import router as map_leads_router
from app.api.v1.meetings import router as meetings_router
from app.api.v1.network import router as network_router
from app.api.v1.notifications import router as notifications_router
from app.api.v1.profile import router as profile_router
from app.api.v1.scan_card import router as scan_card_router
from app.api.v1.shared_leads import router as shared_leads_router
from app.api.v1.ws import router as ws_router

api_router = APIRouter()
api_router.include_router(admin_router)
api_router.include_router(auth_router)
api_router.include_router(contacts_router)
api_router.include_router(connections_router)
api_router.include_router(notifications_router)
api_router.include_router(chat_router)
api_router.include_router(profile_router)
api_router.include_router(company_media_router)
api_router.include_router(network_router)
api_router.include_router(dashboard_router)
api_router.include_router(easyadserver_router)
api_router.include_router(events_router)
api_router.include_router(leadfinder_router)
api_router.include_router(map_leads_router)
api_router.include_router(meetings_router)
api_router.include_router(scan_card_router)
api_router.include_router(shared_leads_router)
api_router.include_router(ws_router)
