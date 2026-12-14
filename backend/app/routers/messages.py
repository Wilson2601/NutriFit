"""
In-app chat between a coach and one of their clients.

Messages live in the subcollection users/{clientId}/messages, so a thread is
identified by the client's uid. Access rules:
  - a client may only read/write their own thread
  - a coach may only read/write threads of clients assigned to them
"""
from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException

from app.auth import get_current_user
from app.firebase import db
from app.notifications import send_push_notification
from app.chat_image import process_chat_image
from app.photo_check import PhotoError
from app.schemas import MessageRequest

router = APIRouter(prefix="/messages", tags=["messages"])

MAX_LEN = 1000


def _messages_ref(client_id: str):
    return db.collection("users").document(client_id).collection("messages")


def _authorize(user: dict, client_id: str) -> dict:
    """Returns the client's profile if `user` may access this thread, else raises."""
    snap = db.collection("users").document(client_id).get()
    if not snap.exists or snap.to_dict().get("role") != "user":
        raise HTTPException(status_code=404, detail="Conversation not found")
    client = snap.to_dict()
    if user["role"] == "user":
        if user["uid"] != client_id:
            raise HTTPException(status_code=403, detail="You can only open your own conversation")
    elif user["role"] == "coach":
        if client.get("coachId") != user["uid"]:
            raise HTTPException(status_code=404, detail="Client not found in your roster")
    else:
        raise HTTPException(status_code=403, detail="Not allowed")
    return client


def _load_thread(client_id: str) -> list:
    msgs = [{**m.to_dict(), "id": m.id} for m in _messages_ref(client_id).stream()]
    msgs.sort(key=lambda m: m.get("createdAt", ""))
    return msgs


def _public(m: dict) -> dict:
    """A message as sent to the app: the photo itself is fetched separately so polling stays light."""
    out = {k: v for k, v in m.items() if k != "imageB64"}
    out["hasImage"] = bool(m.get("imageB64"))
    return out


def _preview(m: dict) -> str:
    if m.get("text"):
        return m["text"]
    if m.get("imageB64"):
        return "📷 Photo"
    if m.get("recipe"):
        return "🍽 Recipe: " + str(m["recipe"].get("name", ""))
    return ""


@router.get("/threads")
def list_threads(user: dict = Depends(get_current_user)):
    """Coach inbox: one row per client with the latest message and unread count."""
    if user["role"] != "coach":
        raise HTTPException(status_code=403, detail="Requires coach role")
    rows = []
    for snap in db.collection("users").stream():
        c = snap.to_dict()
        if c.get("role") != "user" or c.get("coachId") != user["uid"]:
            continue
        thread = _load_thread(snap.id)
        last = thread[-1] if thread else None
        unread = sum(1 for m in thread if m["senderRole"] == "user" and user["uid"] not in m.get("readBy", []))
        rows.append({
            "clientId": snap.id, "name": c["name"], "initials": c.get("avatarInitials"), "avatarB64": c.get("avatarB64"),
            "lastMessage": _preview(last) if last else None,
            "lastAt": last["createdAt"] if last else None,
            "unread": unread,
        })
    rows.sort(key=lambda r: r["lastAt"] or "", reverse=True)
    return {"threads": rows}


@router.get("/unread-count")
def unread_count(user: dict = Depends(get_current_user)):
    """Badge number: messages from the other side that this user has not read."""
    other = "coach" if user["role"] == "user" else "user"
    if user["role"] == "user":
        thread_ids = [user["uid"]]
    else:
        thread_ids = [s.id for s in db.collection("users").stream()
                      if s.to_dict().get("role") == "user" and s.to_dict().get("coachId") == user["uid"]]
    total = 0
    for cid in thread_ids:
        total += sum(1 for m in _load_thread(cid)
                     if m["senderRole"] == other and user["uid"] not in m.get("readBy", []))
    return {"unread": total}


@router.get("/{client_id}")
def get_thread(client_id: str, user: dict = Depends(get_current_user)):
    client = _authorize(user, client_id)
    thread = _load_thread(client_id)
    return {
        "client": {"id": client_id, "name": client["name"], "initials": client.get("avatarInitials"), "avatarB64": client.get("avatarB64")},
        "messages": [_public(m) for m in thread],
    }


@router.get("/{client_id}/{message_id}/image")
def get_message_image(client_id: str, message_id: str, user: dict = Depends(get_current_user)):
    _authorize(user, client_id)
    snap = _messages_ref(client_id).document(message_id).get()
    if not snap.exists or not snap.to_dict().get("imageB64"):
        raise HTTPException(status_code=404, detail="Photo not found")
    return {"imageBase64": snap.to_dict()["imageB64"]}


@router.post("/{client_id}", status_code=201)
def send_message(client_id: str, payload: MessageRequest, user: dict = Depends(get_current_user)):
    client = _authorize(user, client_id)
    if user["role"] == "user" and not client.get("coachId"):
        raise HTTPException(status_code=403, detail="You do not have a coach yet, so there is nobody to message.")
    text = (payload.text or "").strip()
    if len(text) > MAX_LEN:
        raise HTTPException(status_code=422, detail=f"Message is too long (max {MAX_LEN} characters)")

    image_b64 = None
    if payload.imageBase64:
        try:
            image_b64 = process_chat_image(payload.imageBase64)
        except PhotoError as e:
            raise HTTPException(status_code=422, detail=str(e))

    recipe = None
    if payload.recipeId:
        if user["role"] != "coach":
            raise HTTPException(status_code=403, detail="Only a coach can share a recipe")
        snap = db.collection("recipes").document(payload.recipeId).get()
        if not snap.exists:
            raise HTTPException(status_code=404, detail="Recipe not found")
        r = snap.to_dict()
        recipe = {"id": snap.id, "name": r.get("name", ""), "emoji": r.get("emoji", "🍽"),
                  "imageUrl": r.get("imageUrl"), "calories": r.get("baseCalories", r.get("calories")), "tag": r.get("tag")}

    if not text and not image_b64 and not recipe:
        raise HTTPException(status_code=422, detail="Message cannot be empty")

    msg = {
        "senderId": user["uid"], "senderRole": user["role"], "senderName": user["name"],
        "text": text, "createdAt": datetime.now(timezone.utc).isoformat(),
        "readBy": [user["uid"]],
    }
    if recipe:
        msg["recipe"] = recipe
    if image_b64:
        msg["imageB64"] = image_b64
    _, ref = _messages_ref(client_id).add(msg)

    # Notify the other side of the conversation.
    recipient = client.get("coachId") if user["role"] == "user" else client_id
    if recipient:
        send_push_notification(
            recipient, f"💬 {user['name']}", _preview(msg)[:100],
            data={"type": "chat", "clientId": client_id},
        )
    return {"message": {**_public(msg), "id": ref.id}}


@router.post("/{client_id}/read")
def mark_read(client_id: str, user: dict = Depends(get_current_user)):
    _authorize(user, client_id)
    changed = 0
    for snap in _messages_ref(client_id).stream():
        m = snap.to_dict()
        readers = m.get("readBy", [])
        if user["uid"] not in readers:
            _messages_ref(client_id).document(snap.id).update({"readBy": readers + [user["uid"]]})
            changed += 1
    return {"marked": changed}
