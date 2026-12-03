package deadhorse.top

import chisel3._
import chisel3.util._
import chisel3.simulator.ChiselSim
import chisel3.testing.HasTestingDirectory
import deadhorse.lib.LocalBus
import java.nio.file.Paths
import org.scalatest.funsuite.AnyFunSuite

/** Synchronous test storage for the externally bound retained-memory socket. */
class SocRetainedSocketBench extends RawModule {
  val clk=IO(Input(Clock()));val reset_n=IO(Input(Bool()));val bus=IO(new LocalBus)
  val halted=IO(Input(Bool()));val started=IO(Input(Bool()))
  val loaderBusy=IO(Input(Bool()));val locked=IO(Input(Bool()))
  val memValid=IO(Input(Bool()));val memOffset=IO(Input(UInt(32.W)));val memWord=IO(Input(UInt(32.W)))
  val memReady=IO(Output(Bool()));val memDone=IO(Output(Bool()));val busy=IO(Output(Bool()))
  val dut=Module(new SocRetainedMemory(SocTestFiles.description,externalMemory=true))
  dut.clk:=clk;dut.reset_n:=reset_n;dut.bus<>bus
  dut.halted:=halted;dut.started:=started;dut.loaderBusy:=loaderBusy;dut.locked:=locked
  dut.memValid:=memValid;dut.memOffset:=memOffset;dut.memWord:=memWord
  memReady:=dut.memReady;memDone:=dut.memDone;busy:=dut.busy
  val port=dut.sram.get
  withClock(clk) {
    val memory=SyncReadMem(768,Vec(4,UInt(8.W)))
    port.rdata:=memory.readWrite(port.address,port.wdata.asTypeOf(Vec(4,UInt(8.W))),
      port.mask.asBools,port.enable,port.write).asUInt
  }
}

class SocRetainedSocketSpec extends AnyFunSuite with ChiselSim {
  implicit val outputDirectory: HasTestingDirectory=new HasTestingDirectory {
    def getDirectory=Paths.get("build/asic/retained-socket-test").toAbsolutePath
  }
  def high(x: Bool): Boolean=x.peek().litToBoolean
  test("socket retains loader protection, synchronous reads, all byte masks and reset data") {
    simulateRaw(new SocRetainedSocketBench) { d =>
      d.reset_n.poke(false.B);d.bus.req.poke(false.B);d.bus.bits.poke(0.U.asTypeOf(d.bus.bits))
      d.halted.poke(true.B);d.started.poke(false.B);d.loaderBusy.poke(false.B);d.locked.poke(false.B)
      d.memValid.poke(false.B);d.memOffset.poke(0.U);d.memWord.poke(0.U)
      d.clk.step(2);d.reset_n.poke(true.B);d.clk.step()
      def bus(address: Long, write: Boolean=false, value: BigInt=0, mask: Int=15): (BigInt,Boolean) = {
        d.bus.req.poke(true.B);d.bus.bits.addr.poke(address.U);d.bus.bits.we.poke(write.B)
        d.bus.bits.wdata.poke(value.U);d.bus.bits.be.poke(mask.U);d.bus.bits.origin.poke(0.U)
        var cycles=0
        while(!high(d.bus.gnt)) {d.clk.step();cycles+=1;assert(cycles<8)}
        d.clk.step();d.bus.req.poke(false.B)
        while(!high(d.bus.rvalid)) {d.clk.step();cycles+=1;assert(cycles<12)}
        val result=(d.bus.rdata.peek().litValue,high(d.bus.err));d.clk.step(2);result
      }
      d.loaderBusy.poke(true.B);d.memOffset.poke(0.U);d.memWord.poke("h13579bdf".U);d.memValid.poke(true.B)
      var cycles=0
      while(!high(d.memReady)) {d.clk.step();cycles+=1;assert(cycles<8)}
      d.clk.step();d.memValid.poke(false.B);d.memWord.poke("hdeadbeef".U)
      assert(!high(d.memDone))
      while(!high(d.memDone)) {d.clk.step();cycles+=1;assert(cycles<12)}
      d.clk.step(2);d.loaderBusy.poke(false.B)
      assert(bus(0x30000000L)==(BigInt("13579bdf",16),false))
      assert(bus(0x30000000L,true,BigInt("ffffffff",16))._2)
      assert(bus(0x30000000L)._1==BigInt("13579bdf",16))
      assert(!bus(0x30000800L,true,0)._2)
      var expected=BigInt(0)
      for(mask<-0 until 16) {
        val value=BigInt("a1b2c3d4",16) ^ (BigInt(mask)*BigInt("01010101",16))
        assert(!bus(0x30000800L,true,value,mask)._2)
        for(lane<-0 until 4 if (mask & (1<<lane))!=0) {
          val bits=BigInt(255)<<(8*lane)
          expected=(expected & ~bits) | (value & bits)
        }
        assert(bus(0x30000800L)==(expected,false))
      }
      assert(!bus(0x30000bfcL,true,BigInt("cafebabe",16))._2)
      assert(bus(0x30000c00L)._2)
      d.reset_n.poke(false.B);d.clk.step(2);d.reset_n.poke(true.B);d.clk.step(2)
      assert(bus(0x30000000L)._1==BigInt("13579bdf",16))
      assert(bus(0x30000800L)._1==expected)
      assert(bus(0x30000bfcL)._1==BigInt("cafebabe",16))
    }
  }
}
