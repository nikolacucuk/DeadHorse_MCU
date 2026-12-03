package deadhorse.top

import chisel3._
import chisel3.simulator.ChiselSim
import chisel3.testing.HasTestingDirectory
import deadhorse.dma.{DmaEngine,DmaStandalone}
import java.nio.file.Paths
import org.scalatest.funsuite.AnyFunSuite

/** Boundary admission test for the ASIC's 32 KiB contiguous DMA aperture
  * (16-KiB IMEM 0x2000_0000..0x2000_3FFF + 16-KiB DMEM 0x2000_4000..0x2000_7FFF). */
class SocSplitDmaRangeSpec extends AnyFunSuite with ChiselSim {
  implicit val outputDirectory: HasTestingDirectory=new HasTestingDirectory {
    def getDirectory=Paths.get("build/asic/split-dma-range-test").toAbsolutePath
  }
  test("last bytes and last PWM word are accepted; accesses beyond either bank are rejected") {
    simulateRaw(new DmaEngine(DmaStandalone.endpoints,BigInt("20000000",16),32768)) { d =>
      d.memory.gnt.poke(false.B);d.memory.rvalid.poke(false.B);d.memory.rdata.poke(0.U);d.memory.err.poke(false.B)
      d.peripheral.gnt.poke(false.B);d.peripheral.rvalid.poke(false.B);d.peripheral.rdata.poke(0.U);d.peripheral.err.poke(false.B)
      d.owner.poke(1.U);d.requests.poke(0.U);d.abort.poke(0.U);d.start.poke(0.U)
      for(s<-d.settings) {s.address.poke(0.U);s.count.poke(0.U);s.endpoint.poke(0.U)}
      def check(address: Long,count: Int,endpoint: Int,valid: Boolean): Unit = {
        d.reset_n.poke(false.B);d.clk.step(2);d.reset_n.poke(true.B);d.clk.step()
        d.settings(0).address.poke(address.U);d.settings(0).count.poke(count.U)
        d.settings(0).endpoint.poke(endpoint.U);d.start.poke(1.U);d.clk.step()
        d.start.poke(0.U)
        assert((d.busy.peek().litValue & 1)==(if(valid) 1 else 0))
        assert((d.rejected.peek().litValue & 1)==(if(valid) 0 else 1))
      }
      check(0x20000fffL,1,0,true)
      check(0x20003fffL,1,0,true)
      check(0x20004000L,1,0,true)
      check(0x20007fffL,1,0,true)
      check(0x20007fffL,2,0,false)
      check(0x20008000L,1,0,false)
      check(0x20007ffcL,1,8,true)
      check(0x20007ffcL,2,8,false)
      check(0x1fffffffL,1,0,false)
    }
  }
}
