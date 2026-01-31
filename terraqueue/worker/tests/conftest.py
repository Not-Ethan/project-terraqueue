"""
Shared pytest fixtures for TerraQueue Worker tests.
"""

import json
import os
import pytest
from unittest.mock import MagicMock, patch

# Set test environment variables before importing modules
os.environ.setdefault("SQS_QUEUE_URL", "https://sqs.us-east-1.amazonaws.com/123456789/test-queue")
os.environ.setdefault("AWS_REGION", "us-east-1")
os.environ.setdefault("DB_HOST", "localhost")
os.environ.setdefault("DB_PORT", "5432")
os.environ.setdefault("DB_NAME", "test_terraqueue")
os.environ.setdefault("DB_USERNAME", "postgres")
os.environ.setdefault("DB_PASSWORD", "test_password")


@pytest.fixture
def valid_expense_data():
    """Valid expense message data for testing."""
    return {
        "idempotency_key": "test-key-123",
        "user_id": "user-456",
        "amount": 99.99,
        "currency": "USD",
        "expense_date": "2024-01-15",
        "category": "travel",
        "description": "Business lunch",
        "receipt_url": "https://example.com/receipt.pdf",
        "metadata": {"project": "alpha", "department": "sales"},
    }


@pytest.fixture
def minimal_expense_data():
    """Minimal valid expense data (required fields only)."""
    return {
        "user_id": "user-789",
        "amount": 50.00,
        "expense_date": "2024-02-20",
    }


@pytest.fixture
def sqs_message_factory(valid_expense_data):
    """Factory to create SQS message dictionaries."""
    def _create_message(data=None, message_id="msg-123", receipt_handle="receipt-xyz"):
        if data is None:
            data = valid_expense_data
        return {
            "MessageId": message_id,
            "ReceiptHandle": receipt_handle,
            "Body": json.dumps(data),
            "Attributes": {
                "SentTimestamp": "1640000000000",
                "ApproximateReceiveCount": "1",
            },
        }
    return _create_message


@pytest.fixture
def mock_sqs_client():
    """Mock SQS client for testing."""
    client = MagicMock()
    client.receive_message.return_value = {"Messages": []}
    client.delete_message.return_value = {}
    client.get_queue_attributes.return_value = {
        "Attributes": {"QueueArn": "arn:aws:sqs:us-east-1:123456789:test-queue"}
    }
    return client


@pytest.fixture
def mock_db_manager():
    """Mock DatabaseManager for testing."""
    manager = MagicMock()
    manager.health_check.return_value = True
    return manager


@pytest.fixture
def mock_boto3_client(mock_sqs_client):
    """Patch boto3.client to return mock SQS client."""
    with patch("boto3.client", return_value=mock_sqs_client) as mock:
        yield mock


@pytest.fixture
def mock_db_functions(mock_db_manager):
    """Patch database functions."""
    with patch("main.get_db_manager", return_value=mock_db_manager) as mock_get:
        with patch("main.close_db_manager") as mock_close:
            with patch("main.create_schema") as mock_schema:
                with patch("main.insert_expense") as mock_insert:
                    mock_insert.return_value = {"id": 1, "idempotency_key": "test-key"}
                    yield {
                        "get_db_manager": mock_get,
                        "close_db_manager": mock_close,
                        "create_schema": mock_schema,
                        "insert_expense": mock_insert,
                        "db_manager": mock_db_manager,
                    }
