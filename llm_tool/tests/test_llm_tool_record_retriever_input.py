from odoo.exceptions import UserError
from odoo.tests import tagged

from .common import LLMToolCase


@tagged("post_install", "-at_install")
class TestLLMToolRecordRetrieverInput(LLMToolCase):
    """Wrong names supplied by the caller are the caller's mistake.

    Sentry SPIN11_PROD-6T: an AI client asked for ``partymode_link`` on
    ``club.order`` (no such field) and core's ``ValueError`` was logged as a
    server error. The retriever now answers with a ``UserError`` that names
    what to correct, which the MCP server reports to the caller without
    logging an error.
    """

    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cls.retriever = cls.env.ref("llm_tool.llm_tool_odoo_record_retriever")
        cls.partner = cls.env["res.partner"].create({"name": "Retriever Input"})

    def _retrieve(self, **parameters):
        return self.retriever.execute(parameters)

    def test_unknown_field_is_a_user_error_naming_the_field(self):
        with self.assertRaises(UserError) as caught:
            self._retrieve(
                model="res.partner", fields=["name", "no_such_field_6t"]
            )
        self.assertIn("no_such_field_6t", str(caught.exception))
        self.assertNotIn("name,", str(caught.exception))

    def test_unknown_model_is_a_user_error(self):
        with self.assertRaises(UserError) as caught:
            self._retrieve(model="no.such.model.6t")
        self.assertIn("no.such.model.6t", str(caught.exception))

    def test_unknown_field_in_domain_is_a_user_error(self):
        with self.assertRaises(UserError) as caught:
            self._retrieve(
                model="res.partner", domain=[["no_such_field_6t", "=", 1]]
            )
        self.assertIn("no_such_field_6t", str(caught.exception))

    def test_valid_request_still_returns_the_records(self):
        result = self._retrieve(
            model="res.partner",
            domain=[["id", "=", self.partner.id]],
            fields=["name"],
        )
        self.assertEqual(len(result), 1)
        self.assertEqual(result[0]["name"], "Retriever Input")

    def test_no_fields_returns_all_fields(self):
        result = self._retrieve(
            model="res.partner", domain=[["id", "=", self.partner.id]]
        )
        self.assertEqual(result[0]["id"], self.partner.id)
        self.assertIn("email", result[0])
