import base64
import io

from fastapi.testclient import TestClient
from PIL import Image

from app.main import app
from app.firebase import db
from tests.helpers import new_user

client = TestClient(app)


def _png(size=(1500, 900)) -> str:
    buf = io.BytesIO()
    Image.new("RGB", size, (30, 160, 90)).save(buf, "PNG")
    return base64.b64encode(buf.getvalue()).decode()


def _pair():
    coach_id, coach_h = new_user("coach")
    user_id, user_h = new_user("user", coach_id=coach_id)
    return coach_id, coach_h, user_id, user_h


def test_photo_message_is_resized_and_fetched_separately():
    _, coach_h, user_id, user_h = _pair()
    r = client.post(f"/messages/{user_id}", json={"imageBase64": _png()}, headers=user_h)
    assert r.status_code == 201
    msg = r.json()["message"]
    assert msg["hasImage"] is True and "imageB64" not in msg

    thread = client.get(f"/messages/{user_id}", headers=coach_h).json()["messages"]
    assert thread[-1]["hasImage"] is True and "imageB64" not in thread[-1]

    img = client.get(f"/messages/{user_id}/{msg['id']}/image", headers=coach_h)
    assert img.status_code == 200
    pic = Image.open(io.BytesIO(base64.b64decode(img.json()["imageBase64"])))
    assert max(pic.size) <= 1024


def test_photo_not_visible_to_other_clients_coach():
    _, _, user_id, user_h = _pair()
    msg = client.post(f"/messages/{user_id}", json={"imageBase64": _png()}, headers=user_h).json()["message"]
    _, other_coach_h = new_user("coach")
    assert client.get(f"/messages/{user_id}/{msg['id']}/image", headers=other_coach_h).status_code == 404


def test_bad_photo_and_empty_message_are_refused():
    _, _, user_id, user_h = _pair()
    assert client.post(f"/messages/{user_id}", json={"imageBase64": "bm90IGEgcGljdHVyZQ=="}, headers=user_h).status_code == 422
    assert client.post(f"/messages/{user_id}", json={"text": "  "}, headers=user_h).status_code == 422


def test_coach_shares_recipe_card():
    _, coach_h, user_id, user_h = _pair()
    snap = next(iter(db.collection("recipes").stream()))
    r = client.post(f"/messages/{user_id}", json={"text": "Try this", "recipeId": snap.id}, headers=coach_h)
    assert r.status_code == 201
    card = r.json()["message"]["recipe"]
    assert card["id"] == snap.id and card["name"] == snap.to_dict()["name"]
    assert card["calories"] == snap.to_dict().get("baseCalories")
    thread = client.get(f"/messages/{user_id}", headers=user_h).json()["messages"]
    assert thread[-1]["recipe"]["id"] == snap.id


def test_client_cannot_share_recipe_and_unknown_recipe_is_refused():
    _, coach_h, user_id, user_h = _pair()
    snap = next(iter(db.collection("recipes").stream()))
    assert client.post(f"/messages/{user_id}", json={"recipeId": snap.id}, headers=user_h).status_code == 403
    assert client.post(f"/messages/{user_id}", json={"recipeId": "nope"}, headers=coach_h).status_code == 404


def test_inbox_preview_for_photo_and_recipe():
    coach_id, coach_h, user_id, user_h = _pair()
    client.post(f"/messages/{user_id}", json={"imageBase64": _png()}, headers=user_h)
    rows = client.get("/messages/threads", headers=coach_h).json()["threads"]
    assert rows[0]["lastMessage"] == "📷 Photo"
