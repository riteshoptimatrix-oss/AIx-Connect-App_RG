from fastapi import APIRouter, HTTPException, WebSocket, WebSocketDisconnect, status

from app.database.mongodb import mongodb
from app.services.auth_service import AuthService
from app.services.realtime_hub import realtime_hub

router = APIRouter(tags=["Realtime"])


@router.websocket("/ws")
async def realtime_websocket(websocket: WebSocket) -> None:
    """Authenticate Bearer/query JWT and stream real-time connection and chat events."""
    token = (websocket.query_params.get("token") or "").strip()
    if not token:
        auth_header = websocket.headers.get("authorization") or ""
        if auth_header.lower().startswith("bearer "):
            token = auth_header[7:].strip()

    if not token:
        await websocket.close(code=status.WS_1008_POLICY_VIOLATION)
        return

    try:
        db = mongodb.get_database()
        auth_service = AuthService(db)
        user, _ = await auth_service.verify_token_and_get_user(token)
    except HTTPException:
        await websocket.close(code=status.WS_1008_POLICY_VIOLATION)
        return
    except Exception:
        await websocket.close(code=status.WS_1011_INTERNAL_ERROR)
        return

    await realtime_hub.connect(user.id, websocket)
    try:
        await websocket.send_json({"type": "connected", "payload": {"user_id": user.id}})
        while True:
            raw = await websocket.receive_text()
            if raw.strip().lower() == "ping":
                await websocket.send_json({"type": "pong", "payload": {}})
    except WebSocketDisconnect:
        await realtime_hub.disconnect(user.id, websocket)
    except Exception:
        await realtime_hub.disconnect(user.id, websocket)
