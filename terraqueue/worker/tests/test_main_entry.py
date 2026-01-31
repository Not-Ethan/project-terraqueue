"""
Tests for main entry point functions.
"""

import pytest
from unittest.mock import MagicMock, patch

from main import validate_configuration, main


class TestValidateConfiguration:
    """Test configuration validation."""

    def test_valid_configuration(self):
        """Test validation passes with required env vars."""
        with patch("main.SQS_QUEUE_URL", "https://sqs.example.com/queue"):
            result = validate_configuration()
            assert result is True

    def test_missing_sqs_queue_url(self):
        """Test validation fails without SQS_QUEUE_URL."""
        with patch("main.SQS_QUEUE_URL", None):
            result = validate_configuration()
            assert result is False


class TestMainFunction:
    """Test main entry point."""

    def test_main_returns_1_on_invalid_config(self):
        """Test main returns 1 when configuration is invalid."""
        with patch("main.validate_configuration", return_value=False):
            exit_code = main()
            assert exit_code == 1

    def test_main_returns_1_on_init_failure(self):
        """Test main returns 1 when worker initialization fails."""
        with patch("main.validate_configuration", return_value=True):
            with patch("main.ExpenseWorker") as mock_worker_class:
                mock_worker = MagicMock()
                mock_worker.initialize.return_value = False
                mock_worker_class.return_value = mock_worker

                exit_code = main()

                assert exit_code == 1
                mock_worker.setup_signal_handlers.assert_called_once()
                mock_worker.initialize.assert_called_once()

    def test_main_runs_worker_and_shuts_down(self):
        """Test main runs worker successfully and shuts down."""
        with patch("main.validate_configuration", return_value=True):
            with patch("main.ExpenseWorker") as mock_worker_class:
                mock_worker = MagicMock()
                mock_worker.initialize.return_value = True
                mock_worker_class.return_value = mock_worker

                exit_code = main()

                assert exit_code == 0
                mock_worker.setup_signal_handlers.assert_called_once()
                mock_worker.initialize.assert_called_once()
                mock_worker.run.assert_called_once()
                mock_worker.shutdown.assert_called_once()

    def test_main_returns_1_on_fatal_error(self):
        """Test main returns 1 on unexpected fatal error."""
        with patch("main.validate_configuration", return_value=True):
            with patch("main.ExpenseWorker") as mock_worker_class:
                mock_worker = MagicMock()
                mock_worker.initialize.return_value = True
                mock_worker.run.side_effect = Exception("Fatal error!")
                mock_worker_class.return_value = mock_worker

                exit_code = main()

                assert exit_code == 1
                # Verify shutdown is still called on error
                mock_worker.shutdown.assert_called()

    def test_main_uses_configured_parameters(self):
        """Test main passes correct parameters to ExpenseWorker."""
        with patch("main.validate_configuration", return_value=True):
            with patch("main.SQS_QUEUE_URL", "https://sqs.test.com/my-queue"):
                with patch("main.AWS_REGION", "eu-west-2"):
                    with patch("main.WAIT_TIME_SECONDS", 10):
                        with patch("main.MAX_MESSAGES_PER_POLL", 5):
                            with patch("main.VISIBILITY_TIMEOUT", 45):
                                with patch("main.ExpenseWorker") as mock_worker_class:
                                    mock_worker = MagicMock()
                                    mock_worker.initialize.return_value = True
                                    mock_worker_class.return_value = mock_worker

                                    main()

                                    mock_worker_class.assert_called_once_with(
                                        queue_url="https://sqs.test.com/my-queue",
                                        region_name="eu-west-2",
                                        wait_time_seconds=10,
                                        max_messages=5,
                                        visibility_timeout=45,
                                    )
