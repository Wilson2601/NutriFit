"""Shared rules for daily macro targets (used by the coach and by clients who have no coach)."""
from fastapi import HTTPException

LIMITS = (
    ("Calories", "calories", 500, 8000, "kcal"),
    ("Protein", "proteinG", 10, 500, "g"),
    ("Carbs", "carbsG", 10, 1000, "g"),
    ("Fat", "fatG", 5, 400, "g"),
)

# kcal per kg of body weight per day, by goal (a rough starting point, not medical advice)
KCAL_PER_KG = {"weight_loss": 25, "maintain": 30, "muscle_gain": 35, "performance": 35}
PROTEIN_PER_KG = {"weight_loss": 2.0, "maintain": 1.6, "muscle_gain": 2.0, "performance": 1.8}


def validate_target(payload) -> None:
    for label, attr, lo, hi, unit in LIMITS:
        value = getattr(payload, attr)
        if not lo <= value <= hi:
            raise HTTPException(status_code=422, detail=f"{label} must be between {lo} and {hi} {unit}. Please check the number.")


def suggest_target(weight_kg, goal) -> dict:
    """Simple estimate from body weight and goal: calories by kg, protein by kg, fat 25% of calories, carbs the rest."""
    w = float(weight_kg or 70)
    g = goal if goal in KCAL_PER_KG else "maintain"
    calories = round(w * KCAL_PER_KG[g] / 10) * 10
    protein = round(w * PROTEIN_PER_KG[g])
    fat = round(calories * 0.25 / 9)
    carbs = max(round((calories - protein * 4 - fat * 9) / 4), 10)
    return {"calories": calories, "proteinG": protein, "carbsG": carbs, "fatG": fat}
