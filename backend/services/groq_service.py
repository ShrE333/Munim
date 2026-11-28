import os
from groq import Groq

client = Groq(api_key=os.getenv("GROQ_API_KEY")) if os.getenv("GROQ_API_KEY") else None
MODEL = os.getenv("GROQ_MODEL", "openai/gpt-oss-20b")

def make_reply(user_query: str, inventory_result):
    if inventory_result is None:
        verified = "The medicine was not found in the inventory dataset. Availability is unverified."
    else:
        verified = (
            f"Medicine: {inventory_result['medicine_name']}\n"
            f"Available: {'Yes' if inventory_result['available'] else 'No'}\n"
            f"Expiry date: {inventory_result['exp_date']}"
        )
    if not client:
        if inventory_result is None:
            return "I couldn't verify this medicine in our inventory dataset. Please ask dispensary staff."
        if inventory_result["available"]:
            return f"Yes, {inventory_result['medicine_name']} is listed as available. Please confirm with dispensary staff before visiting."
        return f"Sorry, {inventory_result['medicine_name']} is listed as unavailable. Your inquiry has been recorded for staff review."
    completion = client.chat.completions.create(
        model=MODEL,
        messages=[
            {"role": "system", "content": "You are a polite dispensary inventory assistant. Respond only from the verified inventory result supplied by the backend. Never give dosage, treatment, or substitution advice. If unverified, say so. Keep replies brief."},
            {"role": "user", "content": f"User query: {user_query}\nVerified inventory result:\n{verified}"},
        ],
        temperature=0.2,
    )
    return completion.choices[0].message.content or "Please ask dispensary staff to verify availability."
