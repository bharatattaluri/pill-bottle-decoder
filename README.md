# 💊 Pill Bottle Decoder

Snap a photo of a prescription label and get a plain-English dosing schedule, refill reminders and key warnings, powered by Claude on Amazon Bedrock.

Built for the re:Invent Attendee Hackathon: *Ship it before dinner*.

## How it works

```
Phone camera -> Static page (Amplify) -> Lambda Function URL -> Amazon Bedrock (Claude, vision)
                     ^                                                     |
                     +------------------ JSON schedule --------------------+
```

- `web/index.html`: single page that resizes the photo in the browser, shows the schedule, and builds an `.ics` reminder file client-side
- `lambda/handler.py`: sends the image to Claude via the Bedrock Converse API and returns strict JSON
- No database, no accounts, no images stored

## Deploy

Needs Bedrock model access for Anthropic Claude in your region.

```bash
AWS_PROFILE=<profile> AWS_REGION=us-west-2 ./deploy.sh
```

Override the model with `MODEL_ID=...`.

## Run locally

```bash
python3 -m venv .venv && .venv/bin/pip install boto3
AWS_PROFILE=<profile> AWS_REGION=us-west-2 .venv/bin/python local.py   # http://localhost:8080
```

## Responsible use

Not medical advice. Results show a disclaimer, and fields the model is unsure about are flagged "check this".
The "Try a sample label" button uses a synthetic label, not real patient data.
