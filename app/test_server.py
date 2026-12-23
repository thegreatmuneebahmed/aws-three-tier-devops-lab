import unittest
from unittest.mock import patch

import psycopg
from server import app, database_settings


class ServiceTests(unittest.TestCase):
    def setUp(self):
        self.client = app.test_client()

    def test_health_does_not_depend_on_database(self):
        self.assertEqual(self.client.get("/health").status_code, 200)

    @patch.dict("os.environ", {"DB_HOST": "db", "DB_NAME": "demo",
                              "DATABASE_SECRET": '{"username":"demo","password":"test"}'},
                clear=True)
    @patch("server.psycopg.connect")
    def test_ready_probes_database(self, connect):
        self.assertEqual(self.client.get("/ready").get_json(), {"status": "ready"})
        connect.assert_called_once_with(**database_settings())
        connect.return_value.__enter__.return_value.execute.assert_called_once_with("SELECT 1")

    @patch.dict("os.environ", {"DB_HOST": "db", "DB_NAME": "demo", "DB_USER": "demo",
                              "DB_PASSWORD": "fixture"}, clear=True)
    @patch("server.psycopg.connect", side_effect=psycopg.OperationalError("connection failed"))
    def test_ready_reports_unavailable(self, _connect):
        response = self.client.get("/ready")
        self.assertEqual(response.status_code, 503)
        self.assertEqual(response.get_json(), {"status": "unavailable"})


if __name__ == "__main__":
    unittest.main()
