"""
Tests for ExpenseWorker class.
"""

import json
import signal
import pytest
from unittest.mock import MagicMock, patch, call
from botocore.exceptions import ClientError

from main import ExpenseWorker, ExpenseMessage


class TestExpenseWorkerInit:
    """Test ExpenseWorker initialization."""

    def test_init_with_defaults(self):
        """Test initialization with default parameters."""
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")

        assert worker.queue_url == "https://sqs.example.com/queue"
        assert worker.region_name == "us-east-1"
        assert worker.wait_time_seconds == 20
        assert worker.max_messages == 10
        assert worker.visibility_timeout == 30

    def test_init_with_custom_parameters(self):
        """Test initialization with custom parameters."""
        worker = ExpenseWorker(
            queue_url="https://sqs.eu-west-1.amazonaws.com/queue",
            region_name="eu-west-1",
            wait_time_seconds=15,
            max_messages=5,
            visibility_timeout=60,
        )

        assert worker.queue_url == "https://sqs.eu-west-1.amazonaws.com/queue"
        assert worker.region_name == "eu-west-1"
        assert worker.wait_time_seconds == 15
        assert worker.max_messages == 5
        assert worker.visibility_timeout == 60

    def test_init_enforces_sqs_max_wait_time(self):
        """Test that wait_time_seconds is capped at 20 (SQS maximum)."""
        worker = ExpenseWorker(
            queue_url="https://sqs.example.com/queue",
            wait_time_seconds=30,  # Exceeds SQS max
        )
        assert worker.wait_time_seconds == 20

    def test_init_enforces_sqs_max_messages(self):
        """Test that max_messages is capped at 10 (SQS maximum)."""
        worker = ExpenseWorker(
            queue_url="https://sqs.example.com/queue",
            max_messages=20,  # Exceeds SQS max
        )
        assert worker.max_messages == 10

    def test_init_internal_state(self):
        """Test internal state is properly initialized."""
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")

        assert worker._running is False
        assert worker._shutdown_requested is False
        assert worker._sqs_client is None
        assert worker._db_manager is None
        assert worker._messages_processed == 0
        assert worker._messages_failed == 0
        assert worker._start_time is None


class TestExpenseWorkerSQSClient:
    """Test SQS client lazy initialization."""

    def test_sqs_client_lazy_init(self, mock_boto3_client, mock_sqs_client):
        """Test that SQS client is lazily initialized."""
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")

        assert worker._sqs_client is None
        client = worker.sqs_client  # Trigger lazy init
        assert client == mock_sqs_client
        mock_boto3_client.assert_called_once_with("sqs", region_name="us-east-1")

    def test_sqs_client_reuses_instance(self, mock_boto3_client, mock_sqs_client):
        """Test that SQS client instance is reused."""
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")

        client1 = worker.sqs_client
        client2 = worker.sqs_client

        assert client1 is client2
        assert mock_boto3_client.call_count == 1


class TestExpenseWorkerDBManager:
    """Test database manager lazy initialization."""

    def test_db_manager_lazy_init(self, mock_db_functions):
        """Test that DB manager is lazily initialized."""
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")

        assert worker._db_manager is None
        manager = worker.db_manager  # Trigger lazy init
        assert manager == mock_db_functions["db_manager"]
        mock_db_functions["get_db_manager"].assert_called_once()


class TestExpenseWorkerSignalHandlers:
    """Test signal handling for graceful shutdown."""

    def test_setup_signal_handlers(self):
        """Test that signal handlers are registered."""
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")

        with patch("signal.signal") as mock_signal:
            worker.setup_signal_handlers()

            calls = mock_signal.call_args_list
            assert len(calls) == 2
            # Verify SIGTERM and SIGINT are registered
            signal_nums = {call[0][0] for call in calls}
            assert signal.SIGTERM in signal_nums
            assert signal.SIGINT in signal_nums

    def test_signal_handler_sets_shutdown_flag(self):
        """Test that signal handler sets shutdown flag."""
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")

        captured_handler = None

        def capture_handler(signum, handler):
            nonlocal captured_handler
            if signum == signal.SIGTERM:
                captured_handler = handler

        with patch("signal.signal", side_effect=capture_handler):
            worker.setup_signal_handlers()

        assert not worker._shutdown_requested
        captured_handler(signal.SIGTERM, None)  # Simulate signal
        assert worker._shutdown_requested


class TestExpenseWorkerInitialize:
    """Test worker initialization."""

    def test_initialize_success(self, mock_boto3_client, mock_sqs_client, mock_db_functions):
        """Test successful initialization."""
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")

        result = worker.initialize()

        assert result is True
        mock_db_functions["db_manager"].health_check.assert_called_once()
        mock_sqs_client.get_queue_attributes.assert_called_once()

    def test_initialize_db_health_check_fails(self, mock_boto3_client, mock_db_functions):
        """Test initialization failure when DB health check fails."""
        mock_db_functions["db_manager"].health_check.return_value = False
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")

        result = worker.initialize()

        assert result is False

    def test_initialize_sqs_access_fails(self, mock_boto3_client, mock_sqs_client, mock_db_functions):
        """Test initialization failure when SQS access fails."""
        mock_sqs_client.get_queue_attributes.side_effect = ClientError(
            {"Error": {"Code": "AccessDenied", "Message": "Access Denied"}},
            "GetQueueAttributes"
        )
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")

        result = worker.initialize()

        assert result is False

    def test_initialize_creates_schema_when_enabled(self, mock_boto3_client, mock_sqs_client, mock_db_functions):
        """Test that schema is created when INIT_SCHEMA is enabled."""
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")

        with patch("main.INIT_SCHEMA", True):
            result = worker.initialize()

        assert result is True
        mock_db_functions["create_schema"].assert_called_once()


class TestExpenseWorkerPollMessages:
    """Test SQS message polling."""

    def test_poll_messages_returns_messages(self, mock_boto3_client, mock_sqs_client):
        """Test that poll_messages returns SQS messages."""
        mock_sqs_client.receive_message.return_value = {
            "Messages": [
                {"MessageId": "msg-1", "Body": "{}"},
                {"MessageId": "msg-2", "Body": "{}"},
            ]
        }
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")

        messages = worker.poll_messages()

        assert len(messages) == 2
        assert messages[0]["MessageId"] == "msg-1"
        assert messages[1]["MessageId"] == "msg-2"

    def test_poll_messages_returns_empty_list(self, mock_boto3_client, mock_sqs_client):
        """Test that poll_messages returns empty list when no messages."""
        mock_sqs_client.receive_message.return_value = {}
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")

        messages = worker.poll_messages()

        assert messages == []

    def test_poll_messages_uses_correct_parameters(self, mock_boto3_client, mock_sqs_client):
        """Test that poll_messages uses configured parameters."""
        worker = ExpenseWorker(
            queue_url="https://sqs.example.com/test-queue",
            wait_time_seconds=15,
            max_messages=5,
            visibility_timeout=45,
        )

        worker.poll_messages()

        mock_sqs_client.receive_message.assert_called_once_with(
            QueueUrl="https://sqs.example.com/test-queue",
            MaxNumberOfMessages=5,
            WaitTimeSeconds=15,
            VisibilityTimeout=45,
            AttributeNames=["All"],
            MessageAttributeNames=["All"],
        )

    def test_poll_messages_raises_on_client_error(self, mock_boto3_client, mock_sqs_client):
        """Test that poll_messages raises ClientError on failure."""
        mock_sqs_client.receive_message.side_effect = ClientError(
            {"Error": {"Code": "ServiceUnavailable", "Message": "Service unavailable"}},
            "ReceiveMessage"
        )
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")

        with pytest.raises(ClientError):
            worker.poll_messages()


class TestExpenseWorkerParseMessage:
    """Test SQS message parsing."""

    def test_parse_message_success(self, valid_expense_data, sqs_message_factory):
        """Test successful message parsing."""
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")
        sqs_message = sqs_message_factory(valid_expense_data, message_id="test-msg-id")

        expense = worker.parse_message(sqs_message)

        assert isinstance(expense, ExpenseMessage)
        assert expense.idempotency_key == "test-key-123"
        assert expense.user_id == "user-456"
        assert expense.amount == 99.99

    def test_parse_message_invalid_json(self):
        """Test parsing fails with invalid JSON."""
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")
        sqs_message = {
            "MessageId": "msg-123",
            "Body": "not valid json",
        }

        with pytest.raises(ValueError, match="Invalid JSON"):
            worker.parse_message(sqs_message)

    def test_parse_message_missing_fields(self):
        """Test parsing fails with missing required fields."""
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")
        sqs_message = {
            "MessageId": "msg-123",
            "Body": json.dumps({"category": "food"}),  # Missing required fields
        }

        with pytest.raises(ValueError, match="Missing required fields"):
            worker.parse_message(sqs_message)


class TestExpenseWorkerProcessMessage:
    """Test message processing."""

    def test_process_message_success(
        self, mock_boto3_client, mock_sqs_client, mock_db_functions,
        valid_expense_data, sqs_message_factory
    ):
        """Test successful message processing."""
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")
        sqs_message = sqs_message_factory(valid_expense_data)

        result = worker.process_message(sqs_message)

        assert result is True
        assert worker._messages_processed == 1
        assert worker._messages_failed == 0
        mock_db_functions["insert_expense"].assert_called_once()
        mock_sqs_client.delete_message.assert_called_once()

    def test_process_message_invalid_format_fails(
        self, mock_boto3_client, mock_sqs_client, mock_db_functions
    ):
        """Test that invalid message format fails processing."""
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")
        sqs_message = {
            "MessageId": "msg-123",
            "ReceiptHandle": "receipt-xyz",
            "Body": json.dumps({"invalid": "data"}),
        }

        result = worker.process_message(sqs_message)

        assert result is False
        assert worker._messages_failed == 1
        mock_sqs_client.delete_message.assert_not_called()  # Message not deleted

    def test_process_message_db_error_fails(
        self, mock_boto3_client, mock_sqs_client, mock_db_functions,
        valid_expense_data, sqs_message_factory
    ):
        """Test that database error fails processing."""
        from db import DatabaseError
        mock_db_functions["insert_expense"].side_effect = DatabaseError("Connection failed")

        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")
        sqs_message = sqs_message_factory(valid_expense_data)

        result = worker.process_message(sqs_message)

        assert result is False
        assert worker._messages_failed == 1
        mock_sqs_client.delete_message.assert_not_called()  # Message not deleted


class TestExpenseWorkerDeleteMessage:
    """Test message deletion."""

    def test_delete_message_success(self, mock_boto3_client, mock_sqs_client):
        """Test successful message deletion."""
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")

        worker.delete_message("receipt-handle-xyz")

        mock_sqs_client.delete_message.assert_called_once_with(
            QueueUrl="https://sqs.example.com/queue",
            ReceiptHandle="receipt-handle-xyz",
        )

    def test_delete_message_handles_error(self, mock_boto3_client, mock_sqs_client):
        """Test that delete_message handles errors gracefully."""
        mock_sqs_client.delete_message.side_effect = ClientError(
            {"Error": {"Code": "ReceiptHandleIsInvalid", "Message": "Invalid receipt handle"}},
            "DeleteMessage"
        )
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")

        # Should not raise exception
        worker.delete_message("invalid-receipt")


class TestExpenseWorkerRun:
    """Test main polling loop."""

    def test_run_stops_on_shutdown_request(self, mock_boto3_client, mock_sqs_client):
        """Test that run loop stops when shutdown is requested."""
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")

        # Request shutdown after first poll
        def set_shutdown(*args, **kwargs):
            worker._shutdown_requested = True
            return {"Messages": []}

        mock_sqs_client.receive_message.side_effect = set_shutdown

        worker.run()

        assert worker._running is False

    def test_run_processes_messages(
        self, mock_boto3_client, mock_sqs_client, mock_db_functions,
        valid_expense_data, sqs_message_factory
    ):
        """Test that run loop processes messages."""
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")

        call_count = 0
        def poll_handler(*args, **kwargs):
            nonlocal call_count
            call_count += 1
            if call_count == 1:
                return {"Messages": [sqs_message_factory(valid_expense_data)]}
            worker._shutdown_requested = True
            return {"Messages": []}

        mock_sqs_client.receive_message.side_effect = poll_handler

        worker.run()

        assert worker._messages_processed == 1


class TestExpenseWorkerShutdown:
    """Test graceful shutdown."""

    def test_shutdown_closes_db_connections(self, mock_db_functions):
        """Test that shutdown closes database connections."""
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")
        worker._start_time = 1000.0

        with patch("time.time", return_value=1060.0):
            worker.shutdown()

        mock_db_functions["close_db_manager"].assert_called_once()

    def test_shutdown_logs_statistics(self, mock_db_functions):
        """Test that shutdown logs worker statistics."""
        worker = ExpenseWorker(queue_url="https://sqs.example.com/queue")
        worker._start_time = 1000.0
        worker._messages_processed = 100
        worker._messages_failed = 5

        with patch("time.time", return_value=1060.0):
            # Shutdown should complete without error
            worker.shutdown()
