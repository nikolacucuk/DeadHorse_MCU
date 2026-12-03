import hashlib
import os
import re
from typing import Optional, Tuple

from librelane.common import Path
from librelane.config import Variable
from librelane.state import DesignFormat
from librelane.steps.checker import KLayoutDRC, MetricChecker
from librelane.steps.step import DeferredStepError, MetricsUpdate, State, Step, StepError, ViewsUpdate

from . import pad_cup3

RAW_METRIC = KLayoutDRC.metric_name
WAIVED_METRIC = "klayout__drc_error__count__pad_cup3_waived"
UNWAIVED_METRIC = "klayout__drc_error__count__unwaived"


@Step.factory.register()
class KLayoutDRCPadWaiver(MetricChecker):
    id = "Checker.KLayoutDRCPadWaiver"
    name = "KLayout DRC Checker (pad-only CUP.3 waiver)"
    long_name = "KLayout Design Rule Checker with a pad-only CUP.3 waiver"

    inputs = [DesignFormat.GDS]
    metric_name = RAW_METRIC
    metric_description = "KLayout DRC errors not attributable to unchanged PDK pad cells"

    error_on_var = KLayoutDRC.error_on_var
    config_vars = [
        error_on_var,
        Variable(
            "PAD_CUP3_WAIVER_BASELINE",
            Optional[Path],
            "Pinned standalone pad CUP.3 baseline. Defaults to the plugin's own file.",
        ),
        Variable(
            "PAD_CUP3_DRC_REPORT",
            Optional[Path],
            "Raw KLayout DRC .lyrdb to classify. Defaults to the nearest preceding KLayout.DRC step.",
        ),
    ]

    def _find_report(self) -> str:
        explicit = self.config.get("PAD_CUP3_DRC_REPORT")
        if explicit:
            return str(explicit)
        run_dir = os.path.dirname(os.path.abspath(self.step_dir))
        mine = int(os.path.basename(self.step_dir).split("-", 1)[0])
        found = []
        for name in os.listdir(run_dir):
            match = re.fullmatch(r"(\d+)-klayout-drc", name)
            if match and int(match.group(1)) < mine:
                found.append((int(match.group(1)), name))
        if not found:
            raise StepError("pad CUP.3 waiver: no preceding KLayout.DRC step directory")
        return os.path.join(run_dir, max(found)[1], "reports", "drc.klayout.lyrdb")

    @staticmethod
    def _drc_input(report: str):
        commands = os.path.join(os.path.dirname(os.path.dirname(report)), "COMMANDS")
        if not os.path.isfile(commands):
            return None
        with open(commands, "r", encoding="utf8") as handle:
            match = re.search(r"-rd input=(\S+)", handle.read())
        return match.group(1) if match else None

    @staticmethod
    def _same_file(used: Optional[str], gds: str) -> bool:
        # The original DRC input must still exist and match byte for byte.
        if used is None or not os.path.isfile(used):
            return False
        if os.path.realpath(used) == os.path.realpath(gds):
            return True

        def digest(path: str) -> str:
            h = hashlib.sha256()
            with open(path, "rb") as handle:
                for chunk in iter(lambda: handle.read(1 << 20), b""):
                    h.update(chunk)
            return h.hexdigest()

        return digest(used) == digest(gds)

    def run(self, state_in: State, **kwargs) -> Tuple[ViewsUpdate, MetricsUpdate]:
        total = state_in.metrics.get(RAW_METRIC)
        if total is None:
            raise StepError(f"pad CUP.3 waiver: metric {RAW_METRIC} is missing; was KLayout.DRC run?")
        total = int(total)

        report = self._find_report()
        if not os.path.isfile(report):
            raise StepError(f"pad CUP.3 waiver: raw DRC report {report} not found")
        gds = str(state_in[DesignFormat.GDS])
        baseline = self.config.get("PAD_CUP3_WAIVER_BASELINE") or pad_cup3.DEFAULT_BASELINE
        try:
            summary = pad_cup3.evaluate(report, gds, self.config["PDK_ROOT"], self.config["PDK"], str(baseline))
        except Exception as error:  # any failure to classify must gate, never pass
            raise StepError(f"pad CUP.3 waiver could not classify {report}: {error}") from error

        refusal = summary.get("refused")
        if not refusal and summary["raw_total"] != total:
            refusal = f"report holds {summary['raw_total']} markers but the metric is {total}"
        if not refusal:
            used = self._drc_input(report)
            if not self._same_file(used, gds):
                refusal = f"report provenance ({used}) is missing or differs from the checked GDS ({gds})"
        if refusal:
            summary.update(refused=refusal, waived=0, unwaived=max(total, summary["raw_total"]))
        out_dir = os.path.join(self.step_dir, "reports")
        pad_cup3.write_outputs(summary, out_dir)
        if refusal:
            self.err(f"Pad CUP.3 waiver refused: {refusal}")
            raise StepError(f"pad CUP.3 waiver refused: {refusal}")

        waived, unwaived = summary["waived"], summary["unwaived"]
        metrics = {WAIVED_METRIC: waived, UNWAIVED_METRIC: unwaived}
        if waived:
            self.warn(
                f"{waived} CUP.3 markers waived as unchanged-PDK pad geometry "
                f"(raw metric {total} retained); details in {os.path.relpath(out_dir)}."
            )
        if unwaived > 0:
            message = f"{unwaived} KLayout DRC errors remain after the pad-only CUP.3 waiver."
            if not self.config.get(self.error_on_var.name):
                self.warn(message)
            else:
                self.err(f"{message} - deferred")
                raise DeferredStepError(message)
        return {}, metrics
