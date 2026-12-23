import json
import os

import psycopg
from flask import Flask, jsonify

app = Flask(__name__)


def database_settings():
    secret = json.loads(os.environ.get("DATABASE_SECRET", "{}"))
    return {
        "host": os.environ["DB_HOST"],
        "dbname": os.environ["DB_NAME"],
        "user": secret.get("username") or os.environ["DB_USER"],
        "password": secret.get("password") or os.environ["DB_PASSWORD"],
        "sslmode": os.getenv("DB_SSLMODE", "require"),
        "connect_timeout": 3,
    }


@app.get("/")
def index():
    return jsonify(service="three-tier-demo", readiness="/ready")


@app.get("/health")
def health():
    return jsonify(status="ok")


@app.get("/ready")
def ready():
    try:
        with psycopg.connect(**database_settings()) as connection:
            connection.execute("SELECT 1").fetchone()
    except (psycopg.Error, ValueError, KeyError):
        app.logger.warning("Database readiness check failed")
        return jsonify(status="unavailable"), 503
    return jsonify(status="ready")
