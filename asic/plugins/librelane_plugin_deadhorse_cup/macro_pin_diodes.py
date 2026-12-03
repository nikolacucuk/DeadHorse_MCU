"""Macro-pin antenna diode insertion (substitutes Odb.HeuristicDiodeInsertion)."""

import os
from decimal import Decimal
from typing import List

from librelane.config import Variable
from librelane.steps.odb import FuzzyDiodePlacement
from librelane.steps.openroad import DetailedPlacement, GlobalRouting
from librelane.steps.step import CompositeStep, Step


@Step.factory.register()
class MacroPinDiodePlacement(FuzzyDiodePlacement):
    id = "Odb.MacroPinDiodePlacement"
    name = "Macro-Pin Diode Placement"

    config_vars = [
        Variable(
            "MACRO_PIN_DIODE_THRESHOLD",
            Decimal,
            "Minimum net Manhattan span for a diode at a hard-macro input pin.",
            units="µm",
            default=Decimal(50),
        ),
        Variable(
            "MACRO_PIN_DIODE_MASTERS",
            str,
            "Regex (full match) of hard-macro masters whose input pins get diodes.",
            default=".*",
        ),
        Variable(
            "GPL_CELL_PADDING",
            int,
            "Cell padding value (in sites) for global placement.",
            units="sites",
            pdk=True,
        ),
    ]

    def get_script_path(self):
        return os.path.join(os.path.dirname(__file__), "macro_pin_diodes_odb.py")

    def get_command(self) -> List[str]:
        cell, pin = self.config["DIODE_CELL"].split("/")
        return super(FuzzyDiodePlacement, self).get_command() + [
            "--diode-cell",
            cell,
            "--diode-pin",
            pin,
            "--threshold",
            str(self.config["MACRO_PIN_DIODE_THRESHOLD"]),
            "--master-regex",
            self.config["MACRO_PIN_DIODE_MASTERS"],
        ]

    def run(self, state_in, **kwargs):
        if self.config["DIODE_CELL"] is None:
            return {}, {}
        return super(FuzzyDiodePlacement, self).run(state_in, **kwargs)


@Step.factory.register()
class MacroPinDiodeInsertion(CompositeStep):
    id = "Odb.MacroPinDiodeInsertion"
    name = "Macro-Pin Diode Insertion"
    long_name = "Hard-macro input-pin antenna diode insertion"

    Steps = [MacroPinDiodePlacement, DetailedPlacement, GlobalRouting]
