"""
TerraQueue - Database Layer
Aurora PostgreSQL connection handling with AWS Secrets Manager integration,
connection pooling, and idempotent write operations using idempotency keys.
"""

import json
import logging
import os
from contextlib import contextmanager
from typing import Any, Dict, Optional

import boto3
import psycopg2
from psycopg2 import pool, sql
from psycopg2.extras import RealDictCursor

# Configure logging
logger = logging.getLogger(__name__)


class DatabaseError(Exception):
    """Base exception for database operations."""
    pass


class ConnectionError(DatabaseError):
    """Exception raised for connection-related errors."""
    pass


class DuplicateExpenseError(DatabaseError):
    """Exception raised when attempting to insert a duplicate expense."""
    pass


class DatabaseManager:
    """
    Manages Aurora PostgreSQL connections with connection pooling
    and AWS Secrets Manager integration.
    """

    def __init__(
        self,
        secret_name: Optional[str] = None,
        region_name: Optional[str] = None,
        min_connections: int = 1,
        max_connections: int = 10,
    ):
        """
        Initialize the DatabaseManager.

        Args:
            secret_name: AWS Secrets Manager secret name containing DB credentials.
                         Falls back to DB_SECRET_NAME env var.
            region_name: AWS region. Falls back to AWS_REGION or AWS_DEFAULT_REGION.
            min_connections: Minimum connections in the pool.
            max_connections: Maximum connections in the pool.
        """
        self.secret_name = secret_name or os.environ.get("DB_SECRET_NAME")
        self.region_name = region_name or os.environ.get(
            "AWS_REGION", os.environ.get("AWS_DEFAULT_REGION", "us-east-1")
        )
        self.min_connections = min_connections
        self.max_connections = max_connections
        self._connection_pool: Optional[pool.ThreadedConnectionPool] = None
        self._db_credentials: Optional[Dict[str, Any]] = None

    def _get_db_credentials(self) -> Dict[str, Any]:
        """
        Retrieve database credentials from AWS Secrets Manager.

        Returns:
            Dictionary containing database connection parameters:
            - username: Database username
            - password: Database password
            - host: Database host endpoint
            - port: Database port
            - database: Database name

        Raises:
            ConnectionError: If unable to retrieve credentials.
        """
        if self._db_credentials is not None:
            return self._db_credentials

        if not self.secret_name:
            # Fall back to environment variables for local development
            logger.info("No secret name provided, using environment variables")
            self._db_credentials = {
                "username": os.environ.get("DB_USERNAME", "postgres"),
                "password": os.environ.get("DB_PASSWORD", ""),
                "host": os.environ.get("DB_HOST", "localhost"),
                "port": int(os.environ.get("DB_PORT", "5432")),
                "database": os.environ.get("DB_NAME", "terraqueue"),
            }
            return self._db_credentials

        try:
            logger.info(f"Fetching database credentials from Secrets Manager: {self.secret_name}")
            session = boto3.session.Session()
            client = session.client(
                service_name="secretsmanager",
                region_name=self.region_name,
            )
            response = client.get_secret_value(SecretId=self.secret_name)
            secret_string = response.get("SecretString")

            if not secret_string:
                raise ConnectionError("Secret value is empty")

            self._db_credentials = json.loads(secret_string)
            logger.info("Successfully retrieved database credentials from Secrets Manager")
            return self._db_credentials

        except boto3.exceptions.Boto3Error as e:
            logger.error(f"Failed to retrieve secret from Secrets Manager: {e}")
            raise ConnectionError(f"Failed to retrieve database credentials: {e}") from e
        except json.JSONDecodeError as e:
            logger.error(f"Failed to parse secret JSON: {e}")
            raise ConnectionError(f"Invalid secret format: {e}") from e

    def _create_connection_pool(self) -> pool.ThreadedConnectionPool:
        """
        Create a threaded connection pool for PostgreSQL.

        Returns:
            A ThreadedConnectionPool instance.

        Raises:
            ConnectionError: If unable to create the connection pool.
        """
        credentials = self._get_db_credentials()

        try:
            logger.info(
                f"Creating connection pool to {credentials['host']}:{credentials['port']}"
                f"/{credentials['database']} (min={self.min_connections}, max={self.max_connections})"
            )

            connection_pool = pool.ThreadedConnectionPool(
                minconn=self.min_connections,
                maxconn=self.max_connections,
                host=credentials["host"],
                port=credentials["port"],
                database=credentials["database"],
                user=credentials["username"],
                password=credentials["password"],
                # Connection settings for Aurora PostgreSQL
                connect_timeout=10,
                options="-c statement_timeout=30000",  # 30 second query timeout
            )

            logger.info("Connection pool created successfully")
            return connection_pool

        except psycopg2.Error as e:
            logger.error(f"Failed to create connection pool: {e}")
            raise ConnectionError(f"Failed to create connection pool: {e}") from e

    @property
    def connection_pool(self) -> pool.ThreadedConnectionPool:
        """
        Get or create the connection pool (lazy initialization).

        Returns:
            The ThreadedConnectionPool instance.
        """
        if self._connection_pool is None:
            self._connection_pool = self._create_connection_pool()
        return self._connection_pool

    @contextmanager
    def get_connection(self):
        """
        Context manager for obtaining a database connection from the pool.

        Yields:
            A PostgreSQL connection object.

        Raises:
            ConnectionError: If unable to obtain a connection.
        """
        conn = None
        try:
            conn = self.connection_pool.getconn()
            yield conn
        except psycopg2.pool.PoolError as e:
            logger.error(f"Failed to get connection from pool: {e}")
            raise ConnectionError(f"Connection pool exhausted: {e}") from e
        finally:
            if conn is not None:
                self.connection_pool.putconn(conn)

    @contextmanager
    def get_cursor(self, commit: bool = True):
        """
        Context manager for obtaining a database cursor.

        Args:
            commit: Whether to commit the transaction on success.

        Yields:
            A RealDictCursor for executing queries.

        Raises:
            DatabaseError: If a database error occurs.
        """
        with self.get_connection() as conn:
            cursor = conn.cursor(cursor_factory=RealDictCursor)
            try:
                yield cursor
                if commit:
                    conn.commit()
            except psycopg2.Error as e:
                conn.rollback()
                logger.error(f"Database error, rolled back transaction: {e}")
                raise DatabaseError(f"Database operation failed: {e}") from e
            finally:
                cursor.close()

    def close(self):
        """Close all connections in the pool."""
        if self._connection_pool is not None:
            logger.info("Closing connection pool")
            self._connection_pool.closeall()
            self._connection_pool = None

    def health_check(self) -> bool:
        """
        Perform a health check on the database connection.

        Returns:
            True if the database is reachable, False otherwise.
        """
        try:
            with self.get_cursor() as cursor:
                cursor.execute("SELECT 1")
                result = cursor.fetchone()
                return result is not None
        except (DatabaseError, ConnectionError) as e:
            logger.warning(f"Health check failed: {e}")
            return False


# -----------------------------------------------------------------------------
# Schema Management
# -----------------------------------------------------------------------------

EXPENSES_TABLE_SCHEMA = """
CREATE TABLE IF NOT EXISTS expenses (
    id BIGSERIAL PRIMARY KEY,
    idempotency_key VARCHAR(255) NOT NULL UNIQUE,
    user_id VARCHAR(255) NOT NULL,
    amount DECIMAL(15, 2) NOT NULL,
    currency VARCHAR(3) NOT NULL DEFAULT 'USD',
    category VARCHAR(100),
    description TEXT,
    expense_date DATE NOT NULL,
    receipt_url TEXT,
    metadata JSONB DEFAULT '{}',
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    processed_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

-- Index for idempotency key lookups (fast duplicate detection)
CREATE INDEX IF NOT EXISTS idx_expenses_idempotency_key ON expenses (idempotency_key);

-- Index for user queries
CREATE INDEX IF NOT EXISTS idx_expenses_user_id ON expenses (user_id);

-- Index for date range queries
CREATE INDEX IF NOT EXISTS idx_expenses_expense_date ON expenses (expense_date);

-- Index for category filtering
CREATE INDEX IF NOT EXISTS idx_expenses_category ON expenses (category);

-- Composite index for common query patterns
CREATE INDEX IF NOT EXISTS idx_expenses_user_date ON expenses (user_id, expense_date);

-- Trigger to update updated_at timestamp
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$ language 'plpgsql';

DROP TRIGGER IF EXISTS update_expenses_updated_at ON expenses;
CREATE TRIGGER update_expenses_updated_at
    BEFORE UPDATE ON expenses
    FOR EACH ROW
    EXECUTE FUNCTION update_updated_at_column();
"""


def create_schema(db_manager: DatabaseManager) -> None:
    """
    Create the expenses table schema if it doesn't exist.

    Args:
        db_manager: DatabaseManager instance.

    Raises:
        DatabaseError: If schema creation fails.
    """
    logger.info("Creating database schema...")
    with db_manager.get_cursor() as cursor:
        cursor.execute(EXPENSES_TABLE_SCHEMA)
    logger.info("Database schema created successfully")


def drop_schema(db_manager: DatabaseManager) -> None:
    """
    Drop the expenses table (for testing purposes).

    Args:
        db_manager: DatabaseManager instance.

    Raises:
        DatabaseError: If schema deletion fails.
    """
    logger.warning("Dropping expenses table...")
    with db_manager.get_cursor() as cursor:
        cursor.execute("DROP TABLE IF EXISTS expenses CASCADE")
    logger.info("Expenses table dropped")


# -----------------------------------------------------------------------------
# Idempotent Expense Operations
# -----------------------------------------------------------------------------

def insert_expense(
    db_manager: DatabaseManager,
    idempotency_key: str,
    user_id: str,
    amount: float,
    currency: str,
    expense_date: str,
    category: Optional[str] = None,
    description: Optional[str] = None,
    receipt_url: Optional[str] = None,
    metadata: Optional[Dict[str, Any]] = None,
) -> Dict[str, Any]:
    """
    Insert an expense with idempotency key support.

    This operation is idempotent - if an expense with the same idempotency_key
    already exists, the existing record is returned instead of creating a duplicate.

    Args:
        db_manager: DatabaseManager instance.
        idempotency_key: Unique key for idempotency (e.g., message ID from SQS).
        user_id: ID of the user who owns this expense.
        amount: Expense amount.
        currency: Currency code (e.g., 'USD', 'EUR').
        expense_date: Date of the expense (YYYY-MM-DD format).
        category: Optional expense category.
        description: Optional expense description.
        receipt_url: Optional URL to receipt image/document.
        metadata: Optional additional metadata as JSON.

    Returns:
        Dictionary containing the expense record (either newly created or existing).

    Raises:
        DatabaseError: If the insert operation fails.
    """
    metadata_json = json.dumps(metadata) if metadata else "{}"

    # Use INSERT ... ON CONFLICT for idempotent upsert
    # If the idempotency_key exists, return the existing record
    insert_query = """
        INSERT INTO expenses (
            idempotency_key, user_id, amount, currency, expense_date,
            category, description, receipt_url, metadata
        )
        VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s)
        ON CONFLICT (idempotency_key) DO NOTHING
        RETURNING *;
    """

    select_query = """
        SELECT * FROM expenses WHERE idempotency_key = %s;
    """

    with db_manager.get_cursor() as cursor:
        # Try to insert
        cursor.execute(
            insert_query,
            (
                idempotency_key,
                user_id,
                amount,
                currency,
                expense_date,
                category,
                description,
                receipt_url,
                metadata_json,
            ),
        )

        result = cursor.fetchone()

        if result:
            # Insert succeeded - new record created
            logger.info(f"Created new expense with idempotency_key: {idempotency_key}")
            return dict(result)
        else:
            # Insert was skipped due to conflict - fetch existing record
            cursor.execute(select_query, (idempotency_key,))
            existing = cursor.fetchone()

            if existing:
                logger.info(
                    f"Expense with idempotency_key {idempotency_key} already exists, "
                    f"returning existing record (id={existing['id']})"
                )
                return dict(existing)
            else:
                # This shouldn't happen, but handle it gracefully
                raise DatabaseError(
                    f"Failed to insert or retrieve expense with idempotency_key: {idempotency_key}"
                )


def get_expense_by_idempotency_key(
    db_manager: DatabaseManager,
    idempotency_key: str,
) -> Optional[Dict[str, Any]]:
    """
    Retrieve an expense by its idempotency key.

    Args:
        db_manager: DatabaseManager instance.
        idempotency_key: The idempotency key to look up.

    Returns:
        Dictionary containing the expense record, or None if not found.

    Raises:
        DatabaseError: If the query fails.
    """
    query = "SELECT * FROM expenses WHERE idempotency_key = %s"

    with db_manager.get_cursor() as cursor:
        cursor.execute(query, (idempotency_key,))
        result = cursor.fetchone()
        return dict(result) if result else None


def get_expense_by_id(
    db_manager: DatabaseManager,
    expense_id: int,
) -> Optional[Dict[str, Any]]:
    """
    Retrieve an expense by its ID.

    Args:
        db_manager: DatabaseManager instance.
        expense_id: The expense ID to look up.

    Returns:
        Dictionary containing the expense record, or None if not found.

    Raises:
        DatabaseError: If the query fails.
    """
    query = "SELECT * FROM expenses WHERE id = %s"

    with db_manager.get_cursor() as cursor:
        cursor.execute(query, (expense_id,))
        result = cursor.fetchone()
        return dict(result) if result else None


def get_expenses_by_user(
    db_manager: DatabaseManager,
    user_id: str,
    limit: int = 100,
    offset: int = 0,
) -> list[Dict[str, Any]]:
    """
    Retrieve expenses for a specific user.

    Args:
        db_manager: DatabaseManager instance.
        user_id: The user ID to look up.
        limit: Maximum number of records to return.
        offset: Number of records to skip.

    Returns:
        List of expense records.

    Raises:
        DatabaseError: If the query fails.
    """
    query = """
        SELECT * FROM expenses
        WHERE user_id = %s
        ORDER BY expense_date DESC, created_at DESC
        LIMIT %s OFFSET %s
    """

    with db_manager.get_cursor() as cursor:
        cursor.execute(query, (user_id, limit, offset))
        results = cursor.fetchall()
        return [dict(row) for row in results]


def check_idempotency_key_exists(
    db_manager: DatabaseManager,
    idempotency_key: str,
) -> bool:
    """
    Check if an expense with the given idempotency key already exists.

    This is a lightweight check that can be used before processing
    to skip already-processed messages.

    Args:
        db_manager: DatabaseManager instance.
        idempotency_key: The idempotency key to check.

    Returns:
        True if the idempotency key exists, False otherwise.

    Raises:
        DatabaseError: If the query fails.
    """
    query = "SELECT EXISTS(SELECT 1 FROM expenses WHERE idempotency_key = %s)"

    with db_manager.get_cursor() as cursor:
        cursor.execute(query, (idempotency_key,))
        result = cursor.fetchone()
        return result["exists"] if result else False


# -----------------------------------------------------------------------------
# Global Database Manager Instance (Singleton Pattern)
# -----------------------------------------------------------------------------

_db_manager: Optional[DatabaseManager] = None


def get_db_manager(
    secret_name: Optional[str] = None,
    region_name: Optional[str] = None,
    min_connections: int = 1,
    max_connections: int = 10,
) -> DatabaseManager:
    """
    Get or create the global DatabaseManager instance.

    This implements a singleton pattern to ensure connection pool reuse
    across the application.

    Args:
        secret_name: AWS Secrets Manager secret name.
        region_name: AWS region.
        min_connections: Minimum connections in the pool.
        max_connections: Maximum connections in the pool.

    Returns:
        The global DatabaseManager instance.
    """
    global _db_manager

    if _db_manager is None:
        _db_manager = DatabaseManager(
            secret_name=secret_name,
            region_name=region_name,
            min_connections=min_connections,
            max_connections=max_connections,
        )

    return _db_manager


def close_db_manager() -> None:
    """Close the global DatabaseManager instance."""
    global _db_manager

    if _db_manager is not None:
        _db_manager.close()
        _db_manager = None
