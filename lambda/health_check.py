"""Health check endpoint: logs the request, saves it to DynamoDB and returns the status."""

import json
import os
import uuid
from datetime import UTC, datetime

import boto3

API_KEY_HEADER = "x-api-key"

table = boto3.resource("dynamodb").Table(os.environ["TABLE_NAME"])


def handler(event, context):
    event = remove_api_key(event)
    print(json.dumps(event))

    # API Gateway also checks the payload. This check covers requests that skip it.
    if event.get("httpMethod") != "GET" and not has_payload(event.get("body")):
        return response(400, {"status": "error", "message": "The JSON body must contain the key 'payload'."})

    # DynamoDB items can have at most 400 KB. A larger request fails here and returns a server error.
    table.put_item(Item=to_item(event))
    return response(200, {"status": "healthy", "message": "Request processed and saved."})


def remove_api_key(event):
    """Return a copy of the event without the API key, which API Gateway puts in three places."""
    event = dict(event)

    for field in ("headers", "multiValueHeaders"):
        if event.get(field):
            event[field] = {k: v for k, v in event[field].items() if k.lower() != API_KEY_HEADER}

    request_context = event.get("requestContext") or {}
    if request_context.get("identity"):
        identity = {k: v for k, v in request_context["identity"].items() if k != "apiKey"}
        event["requestContext"] = {**request_context, "identity": identity}

    return event


def has_payload(body):
    try:
        data = json.loads(body or "")
    except ValueError:
        return False
    return isinstance(data, dict) and "payload" in data


def to_item(event):
    identity = (event.get("requestContext") or {}).get("identity") or {}
    return {
        "id": str(uuid.uuid4()),
        "received_at": datetime.now(UTC).isoformat(),
        "method": event.get("httpMethod"),
        "path": event.get("path"),
        "query": event.get("queryStringParameters"),
        "source_ip": identity.get("sourceIp"),
        "user_agent": identity.get("userAgent"),
        "body": event.get("body"),
    }


def response(status_code, body):
    return {
        "statusCode": status_code,
        "headers": {"Content-Type": "application/json"},
        "body": json.dumps(body),
    }
