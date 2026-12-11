import io
import unittest
from unittest.mock import Mock

from api.player import bootstrap, command


class RetiredPlayerServerlessRouteTests(unittest.TestCase):
    def _invoke(self, route):
        instance = object.__new__(route.handler)
        instance.send_response = Mock()
        instance.send_header = Mock()
        instance.end_headers = Mock()
        instance.wfile = io.BytesIO()
        instance.do_POST()
        return instance

    def test_legacy_bootstrap_cannot_mint_a_session(self):
        instance = self._invoke(bootstrap)
        instance.send_response.assert_called_once_with(410)
        self.assertIn(b"Legacy player bootstrap is disabled", instance.wfile.getvalue())
        headers = dict(instance.send_header.call_args_list)
        self.assertIn("Cache-Control", [call.args[0] for call in instance.send_header.call_args_list])
        self.assertIn("no-store", [call.args[1] for call in instance.send_header.call_args_list])

    def test_legacy_command_route_is_disabled(self):
        instance = self._invoke(command)
        instance.send_response.assert_called_once_with(410)
        self.assertIn(b"Legacy player command route is disabled", instance.wfile.getvalue())
        values = {call.args[0]: call.args[1] for call in instance.send_header.call_args_list}
        self.assertEqual(values["Cache-Control"], "no-store")
        self.assertEqual(values["X-Content-Type-Options"], "nosniff")


if __name__ == "__main__":
    unittest.main()
