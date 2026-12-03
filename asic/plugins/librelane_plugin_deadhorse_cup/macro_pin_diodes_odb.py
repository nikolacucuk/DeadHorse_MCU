"""Insert one antenna diode next to each long-net input pin of a hard macro.

The GF180 KLayout antenna deck evaluates thin- and thick-oxide gates
separately and on partial nets.  Hard-macro input pins (OCD SRAM 3.3 V gates,
the Usb macro) therefore fail ANT.16 although OpenROAD's mixed-gate model sees
no violation.  A diode at the macro pin protects that partial net.  Runs under
LibreLane's odbpy environment (``reader`` and ``diodes`` on PYTHONPATH).
"""

import re
from decimal import Decimal

import click

from diodes import DiodeInserter
from reader import click_odb


class MacroPinDiodeInserter(DiodeInserter):
    def __init__(self, reader, master_regex: str, **kwargs):
        super().__init__(reader, **kwargs)
        self.master_re = re.compile(master_regex)
        self.count = 0

    def execute(self):
        for net in self.block.getNets():
            if net.isSpecial() or net.getSigType() in ("POWER", "GROUND", "CLOCK"):
                continue
            span = self.net_manhattan_distance(net) / self.block.getDbUnitsPerMicron()
            if span < self.threshold_microns:
                continue
            src_pos = None
            for iterm in net.getITerms():
                inst = iterm.getInst()
                master = inst.getMaster()
                if not master.isBlock() or not self.master_re.fullmatch(master.getConstName()):
                    continue
                if iterm.getIoType() != "INPUT":
                    continue
                name = f"ANTENNA_{inst.getConstName()}_{iterm.getMTerm().getConstName()}"
                if name in self.insts_by_name:
                    continue
                if src_pos is None:
                    src_pos = self.net_source(net)
                self.insert_diode(net, iterm, src_pos)
                self.insts_by_name[name] = True
                self.count += 1


@click.group()
def cli():
    pass


@click.command()
@click.option("--diode-cell", required=True)
@click.option("--diode-pin", required=True)
@click.option("--threshold", "threshold_microns", type=Decimal, required=True)
@click.option("--master-regex", required=True)
@click_odb
def place(reader, diode_cell, diode_pin, threshold_microns, master_regex):
    inserter = MacroPinDiodeInserter(
        reader,
        master_regex,
        diode_cell=diode_cell,
        diode_pin=diode_pin,
        threshold_microns=threshold_microns,
    )
    inserter.execute()
    print(f"Inserted {inserter.count} macro-pin antenna diodes.")


cli.add_command(place)


if __name__ == "__main__":
    cli()
