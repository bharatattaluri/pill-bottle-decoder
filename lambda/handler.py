import base64
import json
import os

import boto3

MODEL_ID = os.environ.get("MODEL_ID", "us.anthropic.claude-sonnet-4-5-20250929-v1:0")
bedrock = boto3.client("bedrock-runtime")

PROMPT = """You read photos of prescription bottle labels.
Return ONLY a JSON object, no prose, with these keys:
{
  "drug": string or null,
  "strength": string or null,
  "dose": string or null,               // e.g. "1 tablet"
  "route": string or null,              // e.g. "by mouth"
  "times_per_day": integer or null,
  "suggested_times": [string],          // 24h "HH:MM", spread sensibly across waking hours
  "with_food": boolean or null,
  "duration_days": integer or null,
  "refills": integer or null,
  "plain_english": string,              // one or two short sentences a 10-year-old understands
  "warnings": [string],
  "low_confidence": [string]            // keys you were unsure about
}
Use null for anything not on the label. Never invent a drug or dose.
If the image is not a prescription label, return {"error": "not_a_label"}."""


def _resp(status, body):
    return {"statusCode": status, "headers": {"Content-Type": "application/json"}, "body": json.dumps(body)}


def handler(event, context):
    try:
        body = event.get("body") or ""
        if event.get("isBase64Encoded"):
            body = base64.b64decode(body).decode()
        data = json.loads(body)
        img = base64.b64decode(data["image"])
        fmt = data.get("format", "jpeg")
    except Exception:
        return _resp(400, {"error": "bad_request"})

    if len(img) > 4_500_000:
        return _resp(413, {"error": "image_too_large"})

    out = bedrock.converse(
        modelId=MODEL_ID,
        messages=[{
            "role": "user",
            "content": [
                {"image": {"format": fmt, "source": {"bytes": img}}},
                {"text": PROMPT},
            ],
        }],
        inferenceConfig={"maxTokens": 800, "temperature": 0},
    )
    text = out["output"]["message"]["content"][0]["text"].strip()
    start, end = text.find("{"), text.rfind("}")
    try:
        result = json.loads(text[start:end + 1])
    except Exception:
        return _resp(502, {"error": "unparseable_model_output"})
    return _resp(200, result)
