"""
Tests for ExpenseMessage dataclass parsing and validation.
"""

import pytest
from main import ExpenseMessage


class TestExpenseMessageFromDict:
    """Test ExpenseMessage.from_dict() parsing and validation."""

    def test_valid_full_data(self, valid_expense_data):
        """Test parsing a complete, valid expense message."""
        expense = ExpenseMessage.from_dict(valid_expense_data, "msg-fallback")

        assert expense.idempotency_key == "test-key-123"
        assert expense.user_id == "user-456"
        assert expense.amount == 99.99
        assert expense.currency == "USD"
        assert expense.expense_date == "2024-01-15"
        assert expense.category == "travel"
        assert expense.description == "Business lunch"
        assert expense.receipt_url == "https://example.com/receipt.pdf"
        assert expense.metadata == {"project": "alpha", "department": "sales"}

    def test_valid_minimal_data(self, minimal_expense_data):
        """Test parsing minimal valid data with defaults."""
        expense = ExpenseMessage.from_dict(minimal_expense_data, "msg-fallback-id")

        assert expense.idempotency_key == "msg-fallback-id"  # Falls back to message ID
        assert expense.user_id == "user-789"
        assert expense.amount == 50.00
        assert expense.currency == "USD"  # Default value
        assert expense.expense_date == "2024-02-20"
        assert expense.category is None
        assert expense.description is None
        assert expense.receipt_url is None
        assert expense.metadata is None

    def test_idempotency_key_fallback_to_message_id(self, minimal_expense_data):
        """Test that idempotency_key falls back to SQS message ID when not provided."""
        expense = ExpenseMessage.from_dict(minimal_expense_data, "sqs-message-id-xyz")
        assert expense.idempotency_key == "sqs-message-id-xyz"

    def test_idempotency_key_uses_provided_value(self, minimal_expense_data):
        """Test that provided idempotency_key takes precedence over message ID."""
        minimal_expense_data["idempotency_key"] = "custom-key-abc"
        expense = ExpenseMessage.from_dict(minimal_expense_data, "sqs-message-id-xyz")
        assert expense.idempotency_key == "custom-key-abc"

    def test_amount_converted_to_float(self, minimal_expense_data):
        """Test that amount is converted to float from string or int."""
        minimal_expense_data["amount"] = "123.45"
        expense = ExpenseMessage.from_dict(minimal_expense_data, "msg-id")
        assert expense.amount == 123.45
        assert isinstance(expense.amount, float)

        minimal_expense_data["amount"] = 100
        expense = ExpenseMessage.from_dict(minimal_expense_data, "msg-id")
        assert expense.amount == 100.0
        assert isinstance(expense.amount, float)

    def test_user_id_converted_to_string(self, minimal_expense_data):
        """Test that user_id is converted to string from int."""
        minimal_expense_data["user_id"] = 12345
        expense = ExpenseMessage.from_dict(minimal_expense_data, "msg-id")
        assert expense.user_id == "12345"
        assert isinstance(expense.user_id, str)

    def test_missing_user_id_raises_value_error(self, minimal_expense_data):
        """Test that missing user_id raises ValueError."""
        del minimal_expense_data["user_id"]
        with pytest.raises(ValueError, match="Missing required fields.*user_id"):
            ExpenseMessage.from_dict(minimal_expense_data, "msg-id")

    def test_missing_amount_raises_value_error(self, minimal_expense_data):
        """Test that missing amount raises ValueError."""
        del minimal_expense_data["amount"]
        with pytest.raises(ValueError, match="Missing required fields.*amount"):
            ExpenseMessage.from_dict(minimal_expense_data, "msg-id")

    def test_missing_expense_date_raises_value_error(self, minimal_expense_data):
        """Test that missing expense_date raises ValueError."""
        del minimal_expense_data["expense_date"]
        with pytest.raises(ValueError, match="Missing required fields.*expense_date"):
            ExpenseMessage.from_dict(minimal_expense_data, "msg-id")

    def test_missing_multiple_fields_raises_value_error(self):
        """Test that missing multiple fields lists them all."""
        data = {"category": "food"}  # Missing all required fields
        with pytest.raises(ValueError) as exc_info:
            ExpenseMessage.from_dict(data, "msg-id")

        error_message = str(exc_info.value)
        assert "user_id" in error_message
        assert "amount" in error_message
        assert "expense_date" in error_message

    def test_none_required_field_raises_value_error(self, minimal_expense_data):
        """Test that None value for required field raises ValueError."""
        minimal_expense_data["user_id"] = None
        with pytest.raises(ValueError, match="Missing required fields.*user_id"):
            ExpenseMessage.from_dict(minimal_expense_data, "msg-id")

    def test_invalid_amount_format_raises_value_error(self, minimal_expense_data):
        """Test that non-numeric amount raises ValueError."""
        minimal_expense_data["amount"] = "not-a-number"
        with pytest.raises(ValueError, match="Invalid amount value"):
            ExpenseMessage.from_dict(minimal_expense_data, "msg-id")

    def test_invalid_expense_date_format_raises_value_error(self, minimal_expense_data):
        """Test that invalid date format raises ValueError."""
        invalid_dates = [
            "2024/01/15",       # Wrong separator
            "01-15-2024",       # Wrong order
            "2024-1-15",        # Missing leading zeros
            "2024-13-01",       # Invalid month
            "2024-01-32",       # Invalid day
            "not-a-date",       # Not a date
        ]
        for invalid_date in invalid_dates:
            minimal_expense_data["expense_date"] = invalid_date
            with pytest.raises(ValueError, match="Invalid expense_date format"):
                ExpenseMessage.from_dict(minimal_expense_data, "msg-id")

    def test_valid_expense_date_formats(self, minimal_expense_data):
        """Test that valid YYYY-MM-DD dates are accepted."""
        valid_dates = [
            "2024-01-01",
            "2024-12-31",
            "2020-02-29",  # Leap year
            "1999-06-15",
        ]
        for valid_date in valid_dates:
            minimal_expense_data["expense_date"] = valid_date
            expense = ExpenseMessage.from_dict(minimal_expense_data, "msg-id")
            assert expense.expense_date == valid_date

    def test_empty_string_idempotency_key_falls_back(self, minimal_expense_data):
        """Test that empty string idempotency_key falls back to message ID."""
        minimal_expense_data["idempotency_key"] = ""
        expense = ExpenseMessage.from_dict(minimal_expense_data, "fallback-msg-id")
        assert expense.idempotency_key == "fallback-msg-id"

    def test_different_currencies(self, minimal_expense_data):
        """Test that different currency codes are accepted."""
        currencies = ["USD", "EUR", "GBP", "JPY", "BTC"]
        for currency in currencies:
            minimal_expense_data["currency"] = currency
            expense = ExpenseMessage.from_dict(minimal_expense_data, "msg-id")
            assert expense.currency == currency

    def test_negative_amount_accepted(self, minimal_expense_data):
        """Test that negative amounts are accepted (for refunds)."""
        minimal_expense_data["amount"] = -50.00
        expense = ExpenseMessage.from_dict(minimal_expense_data, "msg-id")
        assert expense.amount == -50.00

    def test_zero_amount_accepted(self, minimal_expense_data):
        """Test that zero amount is accepted."""
        minimal_expense_data["amount"] = 0
        expense = ExpenseMessage.from_dict(minimal_expense_data, "msg-id")
        assert expense.amount == 0.0
