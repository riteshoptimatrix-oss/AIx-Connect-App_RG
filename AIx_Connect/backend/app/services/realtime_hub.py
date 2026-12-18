import asyncio
import logging
from typing import Any, Dict, Iterable, Set

from fastapi import WebSocket

logger = logging.getLogger("aix_connect.realtime")


class RealtimeHub:
    """In-memory WebSocket connection registry keyed by authenticated user_id."""

    def __init__(self) -> None:
        self._connections: Dict[str, Set[WebSocket]] = {}
        self._lock = asyncio.Lock()

    async def connect(self, user_id: str, websocket: WebSocket) -> None:
        await websocket.accept()
        async with self._lock:
            self._connections.setdefault(user_id, set()).add(websocket)

    async def disconnect(self, user_id: str, websocket: WebSocket) -> None:
        async with self._lock:
            sockets = self._connections.get(user_id)
            if not sockets:
                return
            sockets.discard(websocket)
            if not sockets:
                self._connections.pop(user_id, None)

    async def emit_to_users(
        self,
        user_ids: Iterable[str],
        event_type: str,
        payload: Dict[str, Any],
    ) -> None:
        message = {"type": event_type, "payload": payload}
        targets = {str(uid) for uid in user_ids if uid}
        if not targets:
            return

        async with self._lock:
            sockets_to_send: list[tuple[str, WebSocket]] = [
                (uid, ws)
                for uid in targets
                for ws in list(self._connections.get(uid, ()))
            ]

        stale: list[tuple[str, WebSocket]] = []
        for uid, ws in sockets_to_send:
            try:
                await ws.send_json(message)
            except Exception as exc:
                logger.debug("Removing stale WebSocket for user %s: %s", uid, exc)
                stale.append((uid, ws))

        if stale:
            async with self._lock:
                for uid, ws in stale:
                    bucket = self._connections.get(uid)
                    if bucket:
                        bucket.discard(ws)
                        if not bucket:
                            self._connections.pop(uid, None)


realtime_hub = RealtimeHub()
