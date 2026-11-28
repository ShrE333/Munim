import re
from pathlib import Path
import pandas as pd

DATA_FILE = Path(__file__).resolve().parent.parent / "data" / "medicine_inventory.xlsx"

STOP_WORDS = {
    "is", "are", "the", "a", "an", "available", "availability", "do", "you",
    "have", "has", "can", "i", "get", "need", "want", "please", "tell", "me",
    "whether", "in", "stock", "what", "any", "of", "for", "it", "there", "this"
}

DOSAGE_FORMS = {
    "tablet", "tablets", "capsule", "capsules", "syrup", "injection",
    "injections", "cream", "ointment", "drops", "spray", "inhaler",
    "sachet", "powder", "tab", "tabs", "cap", "caps"
}


def normalize(text):
    text = str(text).lower()
    text = re.sub(r"(\d)([a-z])", r"\1 \2", text)   # "500mg" -> "500 mg"
    text = re.sub(r"([a-z])(\d)", r"\1 \2", text)   # "mg500" -> "mg 500"
    return re.sub(r"[^a-z0-9]+", " ", text).strip()


def lookup_medicine(query: str):
    df = pd.read_excel(DATA_FILE)
    df.columns = df.columns.str.strip()

    query_words = set(normalize(query).split()) - STOP_WORDS - DOSAGE_FORMS
    if not query_words:
        return None

    matches = []
    for _, row in df.iterrows():
        core_words = set(normalize(row["Medicine Name"]).split()) - DOSAGE_FORMS
        if query_words.issubset(core_words):
            matches.append((row, core_words))

    if not matches:
        return None

    if len(matches) > 1:
        # If the user's words exactly equal one medicine's words, pick it
        exact = [r for r, words in matches if words == query_words]
        if len(exact) == 1:
            matches = [(exact[0], None)]
        else:
            return {
                "found": True,
                "ambiguous": True,
                "suggestions": [str(r["Medicine Name"]) for r, _ in matches],
            }

    medicine = matches[0][0]
    return {
        "found": True,
        "ambiguous": False,
        "medicine_name": str(medicine["Medicine Name"]),
        "mfg_date": str(pd.to_datetime(medicine["Mfg Date"]).date()),
        "exp_date": str(pd.to_datetime(medicine["Exp. Date"]).date()),
        "available": str(medicine["Available"]).strip().lower() == "yes",
    }