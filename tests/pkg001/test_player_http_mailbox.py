"""Player HTTP transport accepts bounded internal mailbox message commands."""
import unittest

from runtime.player_http import MAX_BODY_BYTES, _allowed_command


class PlayerHTTPMailboxTransportTests(unittest.TestCase):
    def test_bounded_message_command_is_allowed(self):
        command = 'mail send person:1001 "Shift update" "' + ("x" * 7000) + '"'
        self.assertTrue(_allowed_command(command))
        self.assertGreater(MAX_BODY_BYTES, 8000)

    def test_oversized_command_is_rejected(self):
        command = 'mail send person:1001 "Shift update" "' + ("x" * 10000) + '"'
        self.assertFalse(_allowed_command(command))


if __name__ == "__main__":
    unittest.main()
