package deadhorse.usb

import _root_.circt.stage.ChiselStage
import java.nio.file.{Files, Paths}

/** Emit the native `Usb` block alone, with the same SoC owner constant and firtool
  * lowering as `EmitI1Peripherals`, for standalone hard-macro flows.
  *
  * Usage: EmitUsbMacro <output-under-build> <usb_regs.json> [base-hex] [owner] [vid] [pid]
  * The default base and owner reproduce the production SoC instance. VID/PID are
  * identity values owned by the product, not defaults chosen here.
  */
object EmitUsbMacro {
  def main(args: Array[String]): Unit = {
    require(args.length >= 2 && args.length <= 6, "EmitUsbMacro <output-under-build> <usb_regs.json> [base-hex] [owner] [vid] [pid]")
    val build = Paths.get("build").toAbsolutePath.normalize
    val output = Paths.get(args(0)).toAbsolutePath.normalize
    require(output.startsWith(build) && output != build, "output must be under build")
    val base = if (args.length > 2) BigInt(args(2).stripPrefix("0x"), 16) else BigInt(0x40040800L)
    val owner = if (args.length > 3) args(3).toInt else 1
    val vid = if (args.length > 4) Integer.decode(args(4)).intValue else 0
    val pid = if (args.length > 5) Integer.decode(args(5)).intValue else 0
    Files.createDirectories(output)
    ChiselStage.emitSystemVerilogFile(new Usb(args(1), base = base, vid = vid, pid = pid, ownerId = Some(owner)),
      Array("--target-dir", output.toString),
      Array("--disable-all-randomization", "--strip-debug-info",
        "--preserve-values=named", "--verification-flavor=immediate",
        "--lower-to-core", "--lowering-options=disallowLocalVariables,disallowPackedArrays"))
  }
}
