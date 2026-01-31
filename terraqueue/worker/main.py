#!/usr/bin/env python3
"""
TerraQueue - Main Worker Application
SQS polling loop with message processing, graceful shutdown handling,
and integration with the Aurora PostgreSQL database layer.
"""

import json
import logging
import os
import signal
import sys
import time
from dataclasses import dataclass
from datetime import datetime
from typing import Any, Dict, List, Optional

import boto3
from botocore.exceptions import ClientError

from db import (
    DatabaseError,
    close_db_manager,
    create_schema,
    get_db_manager,
    insert_expense,
)

# -----------------------------------------------------------------------------
# Configuration
# -----------------------------------------------------------------------------

# Configure logging
LOG_LEVEL = os.environ.get("LOG_LEVEL", "INFO").upper()
logging.basicConfig(
    level=getattr(logging, LOG_LEVEL, logging.INFO),
    format="%(asctime)s - %(name)s - %(levelname)s - %(message)s",
    handlers=[logging.StreamHandler(sys.stdout)],
)
logger = logging.getLogger("terraqueue.worker")

# Environment configuration
SQS_QUEUE_URL = os.environ.get("SQS_QUEUE_URL")
AWS_REGION = os.environ.get("AWS_REGION", os.environ.get("AWS_DEFAULT_REGION", "us-east-1"))
WAIT_TIME_SECONDS = int(os.environ.get("SQS_WAIT_TIME_SECONDS", "20"))
MAX_MESSAGES_PER_POLL = int(os.environ.get("SQS_MAX_MESSAGES", "10"))
VISIBILITY_TIMEOUT = int(os.environ.get("SQS_VISIBILITY_TIMEOUT", "30"))
POLL_INTERVAL_ON_ERROR = int(os.environ.get("POLL_INTERVAL_ON_ERROR", "5"))
DB_SECRET_NAME = os.environ.get("DB_SECRET_NAME")
INIT_SCHEMA = os.environ.get("INIT_SCHEMA", "false").lower() == "true"


# -----------------------------------------------------------------------------
# Data Classes
# -----------------------------------------------------------------------------

@dataclass
class ExpenseMessage:
    """Parsed expense message from SQS."""
    idempotency_key: str
    user_id: str
    amount: float
    currency: str
    expense_date: str
    category: Optional[str] = None
    description: Optional[str] = None
    receipt_url: Optional[str] = None
    metadata: Optional[Dict[str, Any]] = None

    @classmethod
    def from_dict(cls, data: Dict[str, Any], message_id: str) -> "ExpenseMessage":
        """
        Create an ExpenseMessage from a dictionary.

        Uses the SQS message ID as the idempotency key if not provided.

        Args:
            data: Dictionary containing expense data.
            message_id: SQS message ID (used as default idempotency key).

        Returns:
            ExpenseMessage instance.

        Raises:
            ValueError: If required fields are missing or invalid.
        """
        # Use provided idempotency_key or fall back to SQS message ID
        idempotency_key = data.get("idempotency_key") or message_id

        # Validate required fields
        required_fields = ["user_id", "amount", "expense_date"]
        missing_fields = [f for f in required_fields if f not in data or data[f] is None]

        if missing_fields:
            raise ValueError(f"Missing required fields: {', '.join(missing_fields)}")

        # Validate amount is a number
        try:
            amount = float(data["amount"])
        except (TypeError, ValueError) as e:
            raise ValueError(f"Invalid amount value: {data.get('amount')}") from e

        # Validate expense_date format (YYYY-MM-DD)
        expense_date = str(data["expense_date"])
        try:
            datetime.strptime(expense_date, "%Y-%m-%d")
        except ValueError as e:
            raise ValueError(f"Invalid expense_date format (expected YYYY-MM-DD): {expense_date}") from e

        return cls(
            idempotency_key=idempotency_key,
            user_id=str(data["user_id"]),
            amount=amount,
            currency=str(data.get("currency", "USD")),
            expense_date=expense_date,
            category=data.get("category"),
            description=data.get("description"),
            receipt_url=data.get("receipt_url"),
            metadata=data.get("metadata"),
        )


# -----------------------------------------------------------------------------
# Worker Class
# -----------------------------------------------------------------------------

class ExpenseWorker:
    """
    SQS worker that polls for expense messages and processes them.

    Features:
    - Long polling for efficient message retrieval
    - Graceful shutdown handling (SIGTERM, SIGINT)
    - Idempotent message processing via database layer
    - Automatic message deletion after successful processing
    - Failed messages left in queue for redelivery to DLQ
    """

    def __init__(
        self,
        queue_url: str,
        region_name: str = "us-east-1",
        wait_time_seconds: int = 20,
        max_messages: int = 10,
        visibility_timeout: int = 30,
    ):
        """
        Initialize the ExpenseWorker.

        Args:
            queue_url: SQS queue URL to poll.
            region_name: AWS region.
            wait_time_seconds: Long polling wait time (max 20).
            max_messages: Maximum messages per poll (max 10).
            visibility_timeout: Message visibility timeout in seconds.
        """
        self.queue_url = queue_url
        self.region_name = region_name
        self.wait_time_seconds = min(wait_time_seconds, 20)  # SQS max is 20
        self.max_messages = min(max_messages, 10)  # SQS max is 10
        self.visibility_timeout = visibility_timeout

        self._running = False
        self._shutdown_requested = False
        self._sqs_client = None
        self._db_manager = None

        # Statistics
        self._messages_processed = 0
        self._messages_failed = 0
        self._start_time = None

    @property
    def sqs_client(self):
        """Lazy initialization of SQS client."""
        if self._sqs_client is None:
            logger.info(f"Creating SQS client for region: {self.region_name}")
            self._sqs_client = boto3.client("sqs", region_name=self.region_name)
        return self._sqs_client

    @property
    def db_manager(self):
        """Lazy initialization of database manager."""
        if self._db_manager is None:
            logger.info("Initializing database manager")
            self._db_manager = get_db_manager()
        return self._db_manager

    def setup_signal_handlers(self) -> None:
        """Set up signal handlers for graceful shutdown."""
        def signal_handler(signum, frame):
            signal_name = signal.Signals(signum).name
            logger.info(f"Received signal {signal_name}, initiating graceful shutdown...")
            self._shutdown_requested = True

        signal.signal(signal.SIGTERM, signal_handler)
        signal.signal(signal.SIGINT, signal_handler)
        logger.info("Signal handlers registered for SIGTERM and SIGINT")

    def initialize(self) -> bool:
        """
        Initialize the worker (database connection, schema, etc.).

        Returns:
            True if initialization succeeded, False otherwise.
        """
        logger.info("Initializing worker...")

        try:
            # Test database connection
            if not self.db_manager.health_check():
                logger.error("Database health check failed")
                return False
            logger.info("Database connection verified")

            # Optionally create schema
            if INIT_SCHEMA:
                logger.info("Creating database schema...")
                create_schema(self.db_manager)

            # Verify SQS queue is accessible
            try:
                response = self.sqs_client.get_queue_attributes(
                    QueueUrl=self.queue_url,
                    AttributeNames=["QueueArn"]
                )
                queue_arn = response.get("Attributes", {}).get("QueueArn", "unknown")
                logger.info(f"SQS queue verified: {queue_arn}")
            except ClientError as e:
                logger.error(f"Failed to access SQS queue: {e}")
                return False

            logger.info("Worker initialization complete")
            return True

        except Exception as e:
            logger.exception(f"Worker initialization failed: {e}")
            return False

    def poll_messages(self) -> List[Dict[str, Any]]:
        """
        Poll SQS queue for messages using long polling.

        Returns:
            List of SQS message dictionaries.
        """
        try:
            response = self.sqs_client.receive_message(
                QueueUrl=self.queue_url,
                MaxNumberOfMessages=self.max_messages,
                WaitTimeSeconds=self.wait_time_seconds,
                VisibilityTimeout=self.visibility_timeout,
                AttributeNames=["All"],
                MessageAttributeNames=["All"],
            )

            messages = response.get("Messages", [])

            if messages:
                logger.debug(f"Received {len(messages)} message(s) from queue")

            return messages

        except ClientError as e:
            logger.error(f"Error polling SQS queue: {e}")
            raise

    def parse_message(self, sqs_message: Dict[str, Any]) -> ExpenseMessage:
        """
        Parse an SQS message into an ExpenseMessage.

        Args:
            sqs_message: Raw SQS message dictionary.

        Returns:
            Parsed ExpenseMessage.

        Raises:
            ValueError: If message parsing fails.
        """
        message_id = sqs_message.get("MessageId", "unknown")
        body = sqs_message.get("Body", "")

        try:
            data = json.loads(body)
        except json.JSONDecodeError as e:
            raise ValueError(f"Invalid JSON in message body: {e}") from e

        return ExpenseMessage.from_dict(data, message_id)

    def process_message(self, sqs_message: Dict[str, Any]) -> bool:
        """
        Process a single SQS message.

        Args:
            sqs_message: Raw SQS message dictionary.

        Returns:
            True if processing succeeded, False otherwise.
        """
        message_id = sqs_message.get("MessageId", "unknown")
        receipt_handle = sqs_message.get("ReceiptHandle")

        logger.info(f"Processing message: {message_id}")

        try:
            # Parse the message
            expense = self.parse_message(sqs_message)
            logger.debug(
                f"Parsed expense: user={expense.user_id}, amount={expense.amount} {expense.currency}, "
                f"date={expense.expense_date}, idempotency_key={expense.idempotency_key}"
            )

            # Insert expense into database (idempotent operation)
            result = insert_expense(
                db_manager=self.db_manager,
                idempotency_key=expense.idempotency_key,
                user_id=expense.user_id,
                amount=expense.amount,
                currency=expense.currency,
                expense_date=expense.expense_date,
                category=expense.category,
                description=expense.description,
                receipt_url=expense.receipt_url,
                metadata=expense.metadata,
            )

            logger.info(
                f"Expense processed successfully: id={result['id']}, "
                f"idempotency_key={expense.idempotency_key}"
            )

            # Delete message from queue after successful processing
            self.delete_message(receipt_handle)
            self._messages_processed += 1

            return True

        except ValueError as e:
            # Invalid message format - log and let it go to DLQ
            logger.error(f"Invalid message format (message_id={message_id}): {e}")
            self._messages_failed += 1
            # Don't delete - let SQS handle redelivery to DLQ
            return False

        except DatabaseError as e:
            # Database error - don't delete, allow retry
            logger.error(f"Database error processing message (message_id={message_id}): {e}")
            self._messages_failed += 1
            # Don't delete - let SQS handle redelivery
            return False

        except Exception as e:
            # Unexpected error - log and don't delete
            logger.exception(f"Unexpected error processing message (message_id={message_id}): {e}")
            self._messages_failed += 1
            # Don't delete - let SQS handle redelivery
            return False

    def delete_message(self, receipt_handle: str) -> None:
        """
        Delete a message from the SQS queue.

        Args:
            receipt_handle: SQS message receipt handle.
        """
        try:
            self.sqs_client.delete_message(
                QueueUrl=self.queue_url,
                ReceiptHandle=receipt_handle,
            )
            logger.debug("Message deleted from queue")
        except ClientError as e:
            logger.error(f"Failed to delete message from queue: {e}")
            # Don't raise - message will become visible again and be reprocessed

    def run(self) -> None:
        """
        Run the main polling loop.

        Polls SQS for messages and processes them until shutdown is requested.
        """
        self._running = True
        self._start_time = time.time()

        logger.info("Starting main polling loop...")
        logger.info(
            f"Configuration: queue_url={self.queue_url}, "
            f"wait_time={self.wait_time_seconds}s, "
            f"max_messages={self.max_messages}, "
            f"visibility_timeout={self.visibility_timeout}s"
        )

        while not self._shutdown_requested:
            try:
                # Poll for messages
                messages = self.poll_messages()

                if not messages:
                    logger.debug("No messages received, continuing to poll...")
                    continue

                # Process each message
                for message in messages:
                    if self._shutdown_requested:
                        logger.info("Shutdown requested, stopping message processing")
                        break

                    self.process_message(message)

            except ClientError as e:
                # SQS client error - wait before retrying
                logger.error(f"SQS error during polling: {e}")
                if not self._shutdown_requested:
                    logger.info(f"Waiting {POLL_INTERVAL_ON_ERROR}s before retrying...")
                    time.sleep(POLL_INTERVAL_ON_ERROR)

            except Exception as e:
                # Unexpected error - log and continue
                logger.exception(f"Unexpected error in polling loop: {e}")
                if not self._shutdown_requested:
                    logger.info(f"Waiting {POLL_INTERVAL_ON_ERROR}s before retrying...")
                    time.sleep(POLL_INTERVAL_ON_ERROR)

        self._running = False
        logger.info("Polling loop stopped")

    def shutdown(self) -> None:
        """Perform graceful shutdown."""
        logger.info("Performing graceful shutdown...")

        # Calculate runtime statistics
        if self._start_time:
            runtime = time.time() - self._start_time
            logger.info(
                f"Worker statistics: runtime={runtime:.1f}s, "
                f"processed={self._messages_processed}, "
                f"failed={self._messages_failed}"
            )

        # Close database connections
        logger.info("Closing database connections...")
        close_db_manager()

        logger.info("Shutdown complete")


# -----------------------------------------------------------------------------
# Main Entry Point
# -----------------------------------------------------------------------------

def validate_configuration() -> bool:
    """
    Validate required configuration.

    Returns:
        True if configuration is valid, False otherwise.
    """
    errors = []

    if not SQS_QUEUE_URL:
        errors.append("SQS_QUEUE_URL environment variable is required")

    if errors:
        for error in errors:
            logger.error(f"Configuration error: {error}")
        return False

    return True


def main() -> int:
    """
    Main entry point for the worker.

    Returns:
        Exit code (0 for success, non-zero for failure).
    """
    logger.info("TerraQueue Worker starting...")
    logger.info(f"Python version: {sys.version}")
    logger.info(f"Log level: {LOG_LEVEL}")

    # Validate configuration
    if not validate_configuration():
        logger.error("Configuration validation failed")
        return 1

    # Create worker
    worker = ExpenseWorker(
        queue_url=SQS_QUEUE_URL,
        region_name=AWS_REGION,
        wait_time_seconds=WAIT_TIME_SECONDS,
        max_messages=MAX_MESSAGES_PER_POLL,
        visibility_timeout=VISIBILITY_TIMEOUT,
    )

    # Set up signal handlers
    worker.setup_signal_handlers()

    try:
        # Initialize worker
        if not worker.initialize():
            logger.error("Worker initialization failed")
            return 1

        # Run main loop
        worker.run()

        # Graceful shutdown
        worker.shutdown()

        logger.info("TerraQueue Worker stopped successfully")
        return 0

    except Exception as e:
        logger.exception(f"Fatal error: {e}")
        try:
            worker.shutdown()
        except Exception:
            pass
        return 1


if __name__ == "__main__":
    sys.exit(main())
