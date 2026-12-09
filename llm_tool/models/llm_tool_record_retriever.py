import json
import logging
from typing import Any

from odoo import _, api, models
from odoo.exceptions import UserError

_logger = logging.getLogger(__name__)


class LLMToolRecordRetriever(models.Model):
    _inherit = "llm.tool"

    @api.model
    def _get_available_implementations(self):
        implementations = super()._get_available_implementations()
        return implementations + [("odoo_record_retriever", "Odoo Record Retriever")]

    def odoo_record_retriever_execute(
        self,
        model: str,
        domain: list[Any] = [],  # noqa: B006
        fields: list[str] = [],  # noqa: B006
        limit: int = 100,
    ) -> dict[str, Any]:
        """
        Execute the Odoo Record Retriever tool

        Parameters:
            model: The Odoo model to retrieve records from
            domain: Odoo search domain: a list of ``[field, operator, value]`` criteria.
                ``value`` may itself be a list for the ``in`` / ``not in``
                operators, and the logical operators ``&``, ``|`` and ``!``
                appear as bare strings in the same list.
                Example: ``["|", ["id", "in", [1, 2, 3]], ["name", "=", "Bike"]]``
            fields: List of field names to retrieve
            limit: Maximum number of records to retrieve
        """
        _logger.info(
            f"Executing Odoo Record Retriever with: model={model}, domain={domain}, fields={fields}, limit={limit}"
        )
        # The model, the field names and the domain all come from the caller
        # (an AI client that often guesses names). A wrong one is the caller's
        # mistake, not a server fault: answer with a UserError that says what
        # to correct, instead of letting core's ValueError / KeyError surface
        # as an unexpected crash (Sentry SPIN11_PROD-6T).
        if model not in self.env:
            raise UserError(
                _(
                    "Unknown model '%(model)s'. Use the model inspector tool "
                    "to find the right model name.",
                    model=model,
                )
            )
        model_obj = self.env[model]
        unknown_fields = [name for name in fields if name not in model_obj._fields]
        if unknown_fields:
            raise UserError(
                _(
                    "Unknown field(s) on model '%(model)s': %(fields)s. Use "
                    "the model inspector tool to list the fields of this model.",
                    model=model,
                    fields=", ".join(unknown_fields),
                )
            )

        try:
            records = model_obj.search(domain, limit=limit)
        except ValueError as error:
            # e.g. "Invalid field res.partner.foo in leaf ('foo', '=', 1)"
            raise UserError(
                _(
                    "Invalid search domain for model '%(model)s': %(error)s",
                    model=model,
                    error=error,
                )
            ) from error
        result = records.read(fields) if fields else records.read()

        # Convert to serializable format
        return json.loads(json.dumps(result, default=str))
