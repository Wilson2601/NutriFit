from fastapi.testclient import TestClient

from app.main import app
from app.firebase import db
from app.target_rules import suggest_target
from tests.helpers import new_user

client = TestClient(app)
T = {"calories": 2200, "proteinG": 140, "carbsG": 250, "fatG": 70}


def test_client_without_coach_can_set_own_targets():
    uid, h = new_user("user")
    assert client.get("/targets/me", headers=h).json()["editable"] is True
    r = client.put("/targets/me", json=T, headers=h)
    assert r.status_code == 200 and r.json()["target"]["calories"] == 2200
    got = client.get("/targets/me", headers=h).json()
    assert got["target"]["proteinG"] == 140 and got["setBy"] == "self"


def test_client_with_coach_cannot_change_targets():
    coach_id, _ = new_user("coach")
    uid, h = new_user("user", coach_id=coach_id)
    assert client.get("/targets/me", headers=h).json() == {"target": client.get("/targets/me", headers=h).json()["target"], "editable": False, "setBy": "coach"}
    r = client.put("/targets/me", json=T, headers=h)
    assert r.status_code == 403
    assert client.get("/targets/me", headers=h).json()["target"]["calories"] != 2200


def test_out_of_range_values_are_rejected():
    uid, h = new_user("user")
    assert client.put("/targets/me", json={**T, "calories": 100}, headers=h).status_code == 422
    assert client.put("/targets/me", json={**T, "proteinG": 900}, headers=h).status_code == 422


def test_coach_cannot_use_client_endpoint_and_needs_login():
    cid, ch = new_user("coach")
    assert client.put("/targets/me", json=T, headers=ch).status_code == 403
    assert client.put("/targets/me", json=T).status_code == 401


def test_suggested_target_follows_weight_and_goal():
    uid, h = new_user("user")
    db.collection("users").document(uid).update({"weightKg": 80, "goal": "weight_loss"})
    s = client.get("/targets/suggested", headers=h).json()["target"]
    assert s == suggest_target(80, "weight_loss") and s["calories"] == 2000 and s["proteinG"] == 160
    assert abs(s["proteinG"] * 4 + s["carbsG"] * 4 + s["fatG"] * 9 - s["calories"]) < 15


def test_after_getting_a_coach_the_coach_target_wins():
    coach_id, ch = new_user("coach")
    uid, h = new_user("user")
    client.put("/targets/me", json=T, headers=h)
    db.collection("users").document(uid).update({"coachId": coach_id})
    r = client.put(f"/coach/clients/{uid}/targets", json={**T, "calories": 1800}, headers=ch)
    assert r.status_code == 200
    got = client.get("/targets/me", headers=h).json()
    assert got["target"]["calories"] == 1800 and got["editable"] is False


def test_client_without_coach_cannot_send_messages():
    uid, h = new_user("user")
    r = client.post(f"/messages/{uid}", json={"text": "hello"}, headers=h)
    assert r.status_code == 403
