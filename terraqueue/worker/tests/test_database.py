"""
Tests for database layer (db.py).
"""

import json
import os
import pytest
from unittest.mock import MagicMock, patch, PropertyMock

from db import (
    DatabaseManager,
    DatabaseError,
    ConnectionError,
    DuplicateExpenseError,
    create_schema,
    drop_schema,
    insert_expense,
    get_expense_by_id,
    get_expense_by_idempotency_key,
    get_expenses_by_user,
    check_idempotency_key_exists,
    get_db_manager,
    close_db_manager,
)


class TestDatabaseExceptions:
    """Test custom exception hierarchy."""

    def test_database_error_is_exception(self):
        """Test DatabaseError is an Exception."""
        with pytest.raises(DatabaseError):
            raise DatabaseError("Test error")

    def test_connection_error_is_database_error(self):
        """Test ConnectionError is a DatabaseError."""
        with pytest.raises(DatabaseError):
            raise ConnectionError("Connection failed")

    def test_duplicate_expense_error_is_database_error(self):
        """Test DuplicateExpenseError is a DatabaseError."""
        with pytest.raises(DatabaseError):
            raise DuplicateExpenseError("Duplicate key")


class TestDatabaseManagerInit:
    """Test DatabaseManager initialization."""

    def test_init_with_defaults(self):
        """Test initialization with default values."""
        manager = DatabaseManager()

        assert manager.min_connections == 1
        assert manager.max_connections == 10
        assert manager._connection_pool is None
        assert manager._db_credentials is None

    def test_init_with_custom_values(self):
        """Test initialization with custom values."""
        manager = DatabaseManager(
            secret_name="my-secret",
            region_name="eu-west-1",
            min_connections=5,
            max_connections=20,
        )

        assert manager.secret_name == "my-secret"
        assert manager.region_name == "eu-west-1"
        assert manager.min_connections == 5
        assert manager.max_connections == 20

    def test_init_uses_env_vars_for_defaults(self):
        """Test that env vars are used for defaults."""
        with patch.dict(os.environ, {
            "DB_SECRET_NAME": "env-secret",
            "AWS_REGION": "ap-southeast-1"
        }):
            manager = DatabaseManager()

            assert manager.secret_name == "env-secret"
            assert manager.region_name == "ap-southeast-1"


class TestDatabaseManagerCredentials:
    """Test credential retrieval."""

    def test_get_credentials_from_env_vars_no_secret(self):
        """Test credentials from env vars when no secret name provided."""
        with patch.dict(os.environ, {
            "DB_USERNAME": "test_user",
            "DB_PASSWORD": "test_pass",
            "DB_HOST": "test-host.com",
            "DB_PORT": "5433",
            "DB_NAME": "test_db",
        }, clear=False):
            manager = DatabaseManager(secret_name=None)
            creds = manager._get_db_credentials()

            assert creds["username"] == "test_user"
            assert creds["password"] == "test_pass"
            assert creds["host"] == "test-host.com"
            assert creds["port"] == 5433
            assert creds["database"] == "test_db"

    def test_get_credentials_caches_result(self):
        """Test that credentials are cached."""
        manager = DatabaseManager(secret_name=None)
        creds1 = manager._get_db_credentials()
        creds2 = manager._get_db_credentials()

        assert creds1 is creds2

    def test_get_credentials_from_secrets_manager(self):
        """Test credentials retrieved from AWS Secrets Manager."""
        mock_client = MagicMock()
        mock_client.get_secret_value.return_value = {
            "SecretString": json.dumps({
                "username": "secret_user",
                "password": "secret_pass",
                "host": "secret-host.com",
                "port": 5432,
                "database": "secret_db",
            })
        }

        with patch("boto3.session.Session") as mock_session:
            mock_session.return_value.client.return_value = mock_client

            manager = DatabaseManager(secret_name="my-db-secret")
            creds = manager._get_db_credentials()

            assert creds["username"] == "secret_user"
            assert creds["password"] == "secret_pass"
            assert creds["host"] == "secret-host.com"

    def test_get_credentials_raises_on_empty_secret(self):
        """Test ConnectionError raised when secret is empty."""
        mock_client = MagicMock()
        mock_client.get_secret_value.return_value = {"SecretString": None}

        with patch("boto3.session.Session") as mock_session:
            mock_session.return_value.client.return_value = mock_client

            manager = DatabaseManager(secret_name="empty-secret")
            with pytest.raises(ConnectionError, match="Secret value is empty"):
                manager._get_db_credentials()

    def test_get_credentials_raises_on_invalid_json(self):
        """Test ConnectionError raised when secret JSON is invalid."""
        mock_client = MagicMock()
        mock_client.get_secret_value.return_value = {"SecretString": "not valid json"}

        with patch("boto3.session.Session") as mock_session:
            mock_session.return_value.client.return_value = mock_client

            manager = DatabaseManager(secret_name="bad-json-secret")
            with pytest.raises(ConnectionError, match="Invalid secret format"):
                manager._get_db_credentials()


class TestDatabaseManagerConnectionPool:
    """Test connection pool management."""

    def test_connection_pool_lazy_init(self):
        """Test that connection pool is lazily initialized."""
        manager = DatabaseManager(secret_name=None)

        assert manager._connection_pool is None

        # Mock the pool creation to avoid actual DB connection
        with patch.object(manager, "_create_connection_pool") as mock_create:
            mock_pool = MagicMock()
            mock_create.return_value = mock_pool

            pool = manager.connection_pool

            assert pool == mock_pool
            mock_create.assert_called_once()

    def test_connection_pool_reuses_instance(self):
        """Test that connection pool instance is reused."""
        manager = DatabaseManager(secret_name=None)

        with patch.object(manager, "_create_connection_pool") as mock_create:
            mock_pool = MagicMock()
            mock_create.return_value = mock_pool

            pool1 = manager.connection_pool
            pool2 = manager.connection_pool

            assert pool1 is pool2
            assert mock_create.call_count == 1


class TestDatabaseManagerConnections:
    """Test connection context manager."""

    def test_get_connection_returns_and_puts_back(self):
        """Test that get_connection returns connection to pool."""
        manager = DatabaseManager(secret_name=None)
        mock_pool = MagicMock()
        mock_conn = MagicMock()
        mock_pool.getconn.return_value = mock_conn
        manager._connection_pool = mock_pool

        with manager.get_connection() as conn:
            assert conn == mock_conn

        mock_pool.putconn.assert_called_once_with(mock_conn)

    def test_get_connection_handles_pool_error(self):
        """Test that get_connection handles pool exhaustion."""
        import psycopg2.pool
        manager = DatabaseManager(secret_name=None)
        mock_pool = MagicMock()
        mock_pool.getconn.side_effect = psycopg2.pool.PoolError("Pool exhausted")
        manager._connection_pool = mock_pool

        with pytest.raises(ConnectionError, match="Connection pool exhausted"):
            with manager.get_connection():
                pass


class TestDatabaseManagerCursor:
    """Test cursor context manager."""

    def test_get_cursor_commits_on_success(self):
        """Test that get_cursor commits transaction on success."""
        manager = DatabaseManager(secret_name=None)
        mock_conn = MagicMock()
        mock_cursor = MagicMock()
        mock_conn.cursor.return_value = mock_cursor

        with patch.object(manager, "get_connection") as mock_get_conn:
            mock_get_conn.return_value.__enter__ = MagicMock(return_value=mock_conn)
            mock_get_conn.return_value.__exit__ = MagicMock(return_value=False)

            with manager.get_cursor() as cursor:
                cursor.execute("SELECT 1")

            mock_conn.commit.assert_called_once()
            mock_cursor.close.assert_called_once()

    def test_get_cursor_rolls_back_on_error(self):
        """Test that get_cursor rolls back on database error."""
        import psycopg2
        manager = DatabaseManager(secret_name=None)
        mock_conn = MagicMock()
        mock_cursor = MagicMock()
        mock_conn.cursor.return_value = mock_cursor
        mock_cursor.execute.side_effect = psycopg2.Error("Query failed")

        with patch.object(manager, "get_connection") as mock_get_conn:
            mock_get_conn.return_value.__enter__ = MagicMock(return_value=mock_conn)
            mock_get_conn.return_value.__exit__ = MagicMock(return_value=False)

            with pytest.raises(DatabaseError, match="Database operation failed"):
                with manager.get_cursor() as cursor:
                    cursor.execute("BAD QUERY")

            mock_conn.rollback.assert_called_once()


class TestDatabaseManagerClose:
    """Test connection pool closing."""

    def test_close_closes_all_connections(self):
        """Test that close() closes all connections."""
        manager = DatabaseManager(secret_name=None)
        mock_pool = MagicMock()
        manager._connection_pool = mock_pool

        manager.close()

        mock_pool.closeall.assert_called_once()
        assert manager._connection_pool is None

    def test_close_handles_no_pool(self):
        """Test that close() handles case when no pool exists."""
        manager = DatabaseManager(secret_name=None)
        assert manager._connection_pool is None

        # Should not raise
        manager.close()


class TestDatabaseManagerHealthCheck:
    """Test health check functionality."""

    def test_health_check_success(self):
        """Test successful health check."""
        manager = DatabaseManager(secret_name=None)
        mock_cursor = MagicMock()
        mock_cursor.fetchone.return_value = {"?column?": 1}

        with patch.object(manager, "get_cursor") as mock_get_cursor:
            mock_get_cursor.return_value.__enter__ = MagicMock(return_value=mock_cursor)
            mock_get_cursor.return_value.__exit__ = MagicMock(return_value=False)

            result = manager.health_check()

        assert result is True

    def test_health_check_failure(self):
        """Test failed health check."""
        manager = DatabaseManager(secret_name=None)

        with patch.object(manager, "get_cursor") as mock_get_cursor:
            mock_get_cursor.side_effect = ConnectionError("Cannot connect")

            result = manager.health_check()

        assert result is False


class TestSchemaManagement:
    """Test schema creation and dropping."""

    def test_create_schema_executes_ddl(self):
        """Test that create_schema executes schema DDL."""
        mock_manager = MagicMock()
        mock_cursor = MagicMock()
        mock_manager.get_cursor.return_value.__enter__ = MagicMock(return_value=mock_cursor)
        mock_manager.get_cursor.return_value.__exit__ = MagicMock(return_value=False)

        create_schema(mock_manager)

        mock_cursor.execute.assert_called_once()
        # Verify DDL contains expected elements
        call_args = mock_cursor.execute.call_args[0][0]
        assert "CREATE TABLE IF NOT EXISTS expenses" in call_args
        assert "idempotency_key" in call_args

    def test_drop_schema_drops_table(self):
        """Test that drop_schema drops the expenses table."""
        mock_manager = MagicMock()
        mock_cursor = MagicMock()
        mock_manager.get_cursor.return_value.__enter__ = MagicMock(return_value=mock_cursor)
        mock_manager.get_cursor.return_value.__exit__ = MagicMock(return_value=False)

        drop_schema(mock_manager)

        mock_cursor.execute.assert_called_once_with("DROP TABLE IF EXISTS expenses CASCADE")


class TestInsertExpense:
    """Test idempotent expense insertion."""

    def test_insert_expense_new_record(self):
        """Test inserting a new expense."""
        mock_manager = MagicMock()
        mock_cursor = MagicMock()
        mock_cursor.fetchone.return_value = {
            "id": 1,
            "idempotency_key": "key-123",
            "user_id": "user-456",
            "amount": 99.99,
        }
        mock_manager.get_cursor.return_value.__enter__ = MagicMock(return_value=mock_cursor)
        mock_manager.get_cursor.return_value.__exit__ = MagicMock(return_value=False)

        result = insert_expense(
            db_manager=mock_manager,
            idempotency_key="key-123",
            user_id="user-456",
            amount=99.99,
            currency="USD",
            expense_date="2024-01-15",
        )

        assert result["id"] == 1
        assert result["idempotency_key"] == "key-123"

    def test_insert_expense_duplicate_returns_existing(self):
        """Test that duplicate insert returns existing record."""
        mock_manager = MagicMock()
        mock_cursor = MagicMock()

        # First fetchone returns None (insert was skipped)
        # Second fetchone returns existing record
        mock_cursor.fetchone.side_effect = [
            None,  # Insert returned nothing due to conflict
            {"id": 5, "idempotency_key": "key-123", "user_id": "user-456"},  # Existing record
        ]
        mock_manager.get_cursor.return_value.__enter__ = MagicMock(return_value=mock_cursor)
        mock_manager.get_cursor.return_value.__exit__ = MagicMock(return_value=False)

        result = insert_expense(
            db_manager=mock_manager,
            idempotency_key="key-123",
            user_id="user-456",
            amount=99.99,
            currency="USD",
            expense_date="2024-01-15",
        )

        assert result["id"] == 5  # Existing record ID
        assert mock_cursor.execute.call_count == 2  # INSERT then SELECT

    def test_insert_expense_with_all_fields(self):
        """Test inserting expense with all optional fields."""
        mock_manager = MagicMock()
        mock_cursor = MagicMock()
        mock_cursor.fetchone.return_value = {"id": 1, "idempotency_key": "key-123"}
        mock_manager.get_cursor.return_value.__enter__ = MagicMock(return_value=mock_cursor)
        mock_manager.get_cursor.return_value.__exit__ = MagicMock(return_value=False)

        result = insert_expense(
            db_manager=mock_manager,
            idempotency_key="key-123",
            user_id="user-456",
            amount=99.99,
            currency="EUR",
            expense_date="2024-01-15",
            category="travel",
            description="Business trip",
            receipt_url="https://example.com/receipt.pdf",
            metadata={"project": "alpha"},
        )

        assert result is not None
        # Verify execute was called with all parameters
        execute_call = mock_cursor.execute.call_args[0]
        params = execute_call[1]
        assert params[5] == "travel"  # category
        assert params[6] == "Business trip"  # description
        assert params[7] == "https://example.com/receipt.pdf"  # receipt_url
        assert "project" in params[8]  # metadata JSON


class TestGetExpenseByIdempotencyKey:
    """Test expense lookup by idempotency key."""

    def test_get_expense_found(self):
        """Test retrieving existing expense by idempotency key."""
        mock_manager = MagicMock()
        mock_cursor = MagicMock()
        mock_cursor.fetchone.return_value = {
            "id": 1,
            "idempotency_key": "key-123",
            "user_id": "user-456",
        }
        mock_manager.get_cursor.return_value.__enter__ = MagicMock(return_value=mock_cursor)
        mock_manager.get_cursor.return_value.__exit__ = MagicMock(return_value=False)

        result = get_expense_by_idempotency_key(mock_manager, "key-123")

        assert result["id"] == 1
        assert result["idempotency_key"] == "key-123"

    def test_get_expense_not_found(self):
        """Test retrieving non-existent expense returns None."""
        mock_manager = MagicMock()
        mock_cursor = MagicMock()
        mock_cursor.fetchone.return_value = None
        mock_manager.get_cursor.return_value.__enter__ = MagicMock(return_value=mock_cursor)
        mock_manager.get_cursor.return_value.__exit__ = MagicMock(return_value=False)

        result = get_expense_by_idempotency_key(mock_manager, "nonexistent-key")

        assert result is None


class TestGetExpenseById:
    """Test expense lookup by ID."""

    def test_get_expense_by_id_found(self):
        """Test retrieving existing expense by ID."""
        mock_manager = MagicMock()
        mock_cursor = MagicMock()
        mock_cursor.fetchone.return_value = {
            "id": 42,
            "idempotency_key": "key-abc",
            "user_id": "user-xyz",
        }
        mock_manager.get_cursor.return_value.__enter__ = MagicMock(return_value=mock_cursor)
        mock_manager.get_cursor.return_value.__exit__ = MagicMock(return_value=False)

        result = get_expense_by_id(mock_manager, 42)

        assert result["id"] == 42

    def test_get_expense_by_id_not_found(self):
        """Test retrieving non-existent expense by ID returns None."""
        mock_manager = MagicMock()
        mock_cursor = MagicMock()
        mock_cursor.fetchone.return_value = None
        mock_manager.get_cursor.return_value.__enter__ = MagicMock(return_value=mock_cursor)
        mock_manager.get_cursor.return_value.__exit__ = MagicMock(return_value=False)

        result = get_expense_by_id(mock_manager, 999)

        assert result is None


class TestGetExpensesByUser:
    """Test expense lookup by user ID."""

    def test_get_expenses_by_user_returns_list(self):
        """Test retrieving expenses for a user."""
        mock_manager = MagicMock()
        mock_cursor = MagicMock()
        mock_cursor.fetchall.return_value = [
            {"id": 1, "user_id": "user-123", "amount": 50.00},
            {"id": 2, "user_id": "user-123", "amount": 75.00},
        ]
        mock_manager.get_cursor.return_value.__enter__ = MagicMock(return_value=mock_cursor)
        mock_manager.get_cursor.return_value.__exit__ = MagicMock(return_value=False)

        results = get_expenses_by_user(mock_manager, "user-123")

        assert len(results) == 2
        assert results[0]["id"] == 1
        assert results[1]["id"] == 2

    def test_get_expenses_by_user_empty(self):
        """Test retrieving expenses for user with no expenses."""
        mock_manager = MagicMock()
        mock_cursor = MagicMock()
        mock_cursor.fetchall.return_value = []
        mock_manager.get_cursor.return_value.__enter__ = MagicMock(return_value=mock_cursor)
        mock_manager.get_cursor.return_value.__exit__ = MagicMock(return_value=False)

        results = get_expenses_by_user(mock_manager, "user-no-expenses")

        assert results == []

    def test_get_expenses_by_user_with_pagination(self):
        """Test retrieving expenses with limit and offset."""
        mock_manager = MagicMock()
        mock_cursor = MagicMock()
        mock_cursor.fetchall.return_value = []
        mock_manager.get_cursor.return_value.__enter__ = MagicMock(return_value=mock_cursor)
        mock_manager.get_cursor.return_value.__exit__ = MagicMock(return_value=False)

        get_expenses_by_user(mock_manager, "user-123", limit=10, offset=20)

        # Verify query parameters include limit and offset
        call_args = mock_cursor.execute.call_args[0]
        params = call_args[1]
        assert params[1] == 10  # limit
        assert params[2] == 20  # offset


class TestCheckIdempotencyKeyExists:
    """Test idempotency key existence check."""

    def test_key_exists(self):
        """Test checking existing idempotency key."""
        mock_manager = MagicMock()
        mock_cursor = MagicMock()
        mock_cursor.fetchone.return_value = {"exists": True}
        mock_manager.get_cursor.return_value.__enter__ = MagicMock(return_value=mock_cursor)
        mock_manager.get_cursor.return_value.__exit__ = MagicMock(return_value=False)

        result = check_idempotency_key_exists(mock_manager, "existing-key")

        assert result is True

    def test_key_does_not_exist(self):
        """Test checking non-existent idempotency key."""
        mock_manager = MagicMock()
        mock_cursor = MagicMock()
        mock_cursor.fetchone.return_value = {"exists": False}
        mock_manager.get_cursor.return_value.__enter__ = MagicMock(return_value=mock_cursor)
        mock_manager.get_cursor.return_value.__exit__ = MagicMock(return_value=False)

        result = check_idempotency_key_exists(mock_manager, "nonexistent-key")

        assert result is False


class TestGlobalDatabaseManager:
    """Test singleton database manager functions."""

    def test_get_db_manager_creates_instance(self):
        """Test that get_db_manager creates a new instance."""
        import db
        db._db_manager = None  # Reset global state

        with patch.object(db, "DatabaseManager") as mock_class:
            mock_instance = MagicMock()
            mock_class.return_value = mock_instance

            result = get_db_manager()

            assert result == mock_instance
            mock_class.assert_called_once()

    def test_get_db_manager_returns_singleton(self):
        """Test that get_db_manager returns same instance."""
        import db
        mock_instance = MagicMock()
        db._db_manager = mock_instance

        result = get_db_manager()

        assert result is mock_instance

    def test_close_db_manager_closes_and_clears(self):
        """Test that close_db_manager closes and clears instance."""
        import db
        mock_instance = MagicMock()
        db._db_manager = mock_instance

        close_db_manager()

        mock_instance.close.assert_called_once()
        assert db._db_manager is None

    def test_close_db_manager_handles_no_instance(self):
        """Test that close_db_manager handles no existing instance."""
        import db
        db._db_manager = None

        # Should not raise
        close_db_manager()
