package deadhorse.top

import _root_.circt.stage.ChiselStage
import java.nio.file.{Files, Paths}

/** Emit the native lower subsystem without instantiating a performance core.
  *
  * ASIC composition:
  *   trusted lite_boot.S -> bounded retained bootstrap image
  *   SocI1Peripherals   -> generated native lower subsystem
  *   handwritten ASIC   -> selected CPU, ROM, split SRAM and physical pads
  *
  * This is an integration input, not a complete SoC or physical SRAM binding.
  * Its maps and vendor inputs are prepared by the normal production flow.
  */
object EmitI1Peripherals extends App {
  require(args.length == 1, "EmitI1Peripherals <output-under-build>")
  val build = Paths.get("build").toAbsolutePath.normalize
  val output = Paths.get(args(0)).toAbsolutePath.normalize
  val selectedCpu = build.resolve("asic/asic")
  require(output.startsWith(build) && output != build &&
    !output.startsWith(selectedCpu) && !selectedCpu.startsWith(output),
    "output must be under build and must not overwrite the selected CPU")
  Files.createDirectories(output)
  val description = new SocDescription("build/t20/map/soc.json")
  val config = SocProduction.config(8, realUsb = true)
  // The protected, POR-only cold-start image is built from
  // sw/boot/asic/lite_boot.S. Require the exact production input here so a
  // missing prerequisite cannot silently emit an inert recovery path.
  // Refuse to silently emit an inert bootstrap or an oversized program.
  val imagePath = build.resolve("asic/lite_boot.bin")
  require(Files.isRegularFile(imagePath), s"build the trusted lite image first: $imagePath")
  val image = Files.readAllBytes(imagePath).toSeq
  require(image.nonEmpty && image.size <= 2048 && image.size % 4 == 0,
    s"trusted lite image must be 1..2048 bytes and word-aligned, got ${image.size}")
  ChiselStage.emitSystemVerilogFile(new SocI1Peripherals(description, config,
    externalRetainedMemory = true, splitAsicMemory = true, trustedColdImage = image),
    Array("--target-dir", output.toString),
    Array("--disable-all-randomization", "--strip-debug-info",
      "--preserve-values=named", "--verification-flavor=immediate",
      "--lower-to-core", "--lowering-options=disallowLocalVariables,disallowPackedArrays"))
}
