import io
import json
import os
import unittest
from contextlib import redirect_stdout
from unittest.mock import patch

os.environ["TABLE_NAME"] = "test-requests-db"

with patch("boto3.resource"):
    import health_check

API_KEY = "secret-api-key"


def make_event(method, body=None):
    """A REST API proxy event, with the API key in each place where API Gateway puts it."""
    return {
        "httpMethod": method,
        "path": "/health",
        "headers": {"X-Api-Key": API_KEY, "Accept": "*/*"},
        "multiValueHeaders": {"x-api-key": [API_KEY], "Accept": ["*/*"]},
        "queryStringParameters": None,
        "requestContext": {"identity": {"apiKey": API_KEY, "sourceIp": "192.0.2.1", "userAgent": "curl"}},
        "body": body,
    }


class HealthCheckTest(unittest.TestCase):
    def setUp(self):
        health_check.table.reset_mock()

    def call(self, event):
        output = io.StringIO()
        with redirect_stdout(output):
            result = health_check.handler(event, None)
        self.log = output.getvalue()
        return result

    def saved_items(self):
        return [call.kwargs["Item"] for call in health_check.table.put_item.call_args_list]

    def test_valid_requests_are_saved(self):
        for event in (make_event("GET"), make_event("POST", '{"payload": null}')):
            with self.subTest(method=event["httpMethod"]):
                health_check.table.reset_mock()
                result = self.call(event)
                self.assertEqual(result["statusCode"], 200)
                self.assertEqual(
                    json.loads(result["body"]),
                    {"status": "healthy", "message": "Request processed and saved."},
                )
                (item,) = self.saved_items()
                self.assertEqual(item["method"], event["httpMethod"])
                self.assertEqual(item["body"], event["body"])
                self.assertEqual(item["source_ip"], "192.0.2.1")

    def test_each_item_has_a_unique_id(self):
        self.call(make_event("GET"))
        self.call(make_event("GET"))
        first, second = self.saved_items()
        self.assertNotEqual(first["id"], second["id"])

    def test_requests_without_payload_are_rejected(self):
        for body in (None, "", "not json", "{}", "[]", '"payload"', '{"other": 1}'):
            with self.subTest(body=body):
                self.assertEqual(self.call(make_event("POST", body))["statusCode"], 400)
        self.assertEqual(self.call({})["statusCode"], 400)
        self.assertEqual(self.saved_items(), [])

    def test_api_key_is_not_logged_or_saved(self):
        event = make_event("POST", '{"payload": 1}')
        self.call(event)
        self.assertIn("/health", self.log)
        self.assertNotIn(API_KEY, self.log)
        self.assertNotIn(API_KEY, json.dumps(self.saved_items()))


if __name__ == "__main__":
    unittest.main()
