package deadhorse.usb

import chisel3._
import chisel3.simulator.ChiselSim
import chisel3.testing.HasTestingDirectory
import java.nio.file.Paths
import org.scalatest.funsuite.AnyFunSuite
import scala.collection.mutable.ArrayBuffer

/** Evidence for the pad-output multicycle contract in usb_macro.sdc and chip_top.sdc:
  * with reset and VBUS held stable, D+/D-/TX-enable/pull-up change at most once per four
  * USB-clock samples (the UsbBitEnable cadence), over enumeration and bulk traffic.
  */
class UsbOutputCadenceSpec extends AnyFunSuite with ChiselSim {
  implicit val outputDirectory: HasTestingDirectory=new HasTestingDirectory {
    def getDirectory=Paths.get("build/t19/output-cadence-simulation").toAbsolutePath
  }

  private class Monitor(d: UsbWireBench) extends UsbWireHost(d) {
    val changes=Map("dp"->ArrayBuffer.empty[Long],"dn"->ArrayBuffer.empty[Long],
      "oe"->ArrayBuffer.empty[Long],"pullup"->ArrayBuffer.empty[Long])
    var armed=false
    private var last=Map("dp"->false,"dn"->false,"oe"->false,"pullup"->false)
    private var now=0L
    override def step(n: Int=1): Unit={
      for(_<-0 until n) {
        super.step(1);now+=1
        if(armed) {
          val sample=Map("dp"->bool(d.dp),"dn"->bool(d.dn),"oe"->bool(d.oe),"pullup"->bool(d.pullupEnable))
          for((k,v)<-sample;if v!=last(k)) changes(k)+=now
          last=sample
        } else last=Map("dp"->bool(d.dp),"dn"->bool(d.dn),"oe"->bool(d.oe),"pullup"->bool(d.pullupEnable))
      }
    }
    def minSpacing(signal: String): Option[Long]=
      changes(signal).toSeq.sliding(2).collect{case Seq(a: Long,b: Long)=>b-a}.reduceOption(_ min _)
  }

  test("pad outputs change at most once per four USB samples outside reset/VBUS events") {
    simulate(new UsbWireBench) { d=>
      val h=new Monitor(d);h.initialize()
      h.armed=true
      h.read(0,6,0x100,18);h.write(0,5,5);h.read(5,6,0x200,255);h.write(5,9,1)
      val payload=(0 until 16).map(i=>(i*37+5)&255)
      h.token(h.OUT,5,1);h.idle(2);h.data(h.DATA0,payload);assert(h.receive()._1==h.ACK);h.idle(20)
      h.drain(payload.size)
      h.enqueue(payload)
      h.token(h.IN,5,1);assert(h.receive()._2==payload);h.idle(2);h.packet(h.ACK);h.idle(20)
      h.token(h.IN,5,2);assert(h.receive()._1==h.NAK);h.idle(20)
      h.armed=false
      val totalChanges=h.changes.values.map(_.size).sum
      assert(totalChanges>40,s"too little pad activity observed ($totalChanges edges)")
      for(signal<-h.changes.keys.toSeq.sorted) {
        val spacing=h.minSpacing(signal)
        assert(spacing.forall(_>=4),s"$signal changed after only ${spacing.getOrElse(-1L)} samples")
      }
      assert(h.changes("dp").size>20 && h.changes("dn").size>20,"data pins did not toggle")
    }
  }
}
