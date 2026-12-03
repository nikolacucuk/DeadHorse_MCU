package deadhorse.usb

import chisel3._
import chisel3.simulator.ChiselSim
import chisel3.testing.HasTestingDirectory
import java.nio.file.Paths
import org.scalatest.funsuite.AnyFunSuite

/** USB 2.0 9.4.5/9.4.9/9.4.10: endpoint Halt, GET_STATUS and SET_INTERFACE, observed on the wire. */
class UsbHaltSpec extends AnyFunSuite with ChiselSim {
  implicit val outputDirectory: HasTestingDirectory=new HasTestingDirectory {
    def getDirectory=Paths.get("build/t19/halt-simulation").toAbsolutePath
  }
  private def status(h: UsbWireHost,endpoint: Int,address: Int=5)=
    h.read(address,0,0,2,kind=0x82,index=endpoint)
  private def feature(h: UsbWireHost,request: Int,endpoint: Int,address: Int=5): Unit={
    h.setup(address,h.setupBytes(0x02,request,0,endpoint,0));h.statusWrite(address)
  }
  private def rejected(h: UsbWireHost,bytes: Seq[Int],address: Int=5): Unit={
    h.setup(address,bytes);h.token(h.IN,address,0)
    assert(h.receive()._1==h.STALL,s"request ${bytes.map(_.toHexString)} must STALL")
    h.idle(4)
  }
  private def out(h: UsbWireHost,d: UsbWirePorts,pid: Int,bytes: Seq[Int],expect: Int): Unit={
    h.token(h.OUT,5,1);h.idle(2);h.data(pid,bytes)
    assert(h.receive()._1==expect,s"OUT response, expected PID $expect");h.idle(30)
  }

  test("endpoint status is unavailable before configuration and Halt requests are request errors") {
    simulate(new UsbWireBench) { d=>
      val h=new UsbWireHost(d);h.initialize();h.write(0,5,5)
      for(request<-Seq(0,1,3);endpoint<-Seq(0x01,0x81,0x82)) {
        val kind=if(request==0)0x82 else 0x02
        val length=if(request==0)2 else 0
        rejected(h,h.setupBytes(kind,request,0,endpoint,length))
      }
      assert(status(h,0)==Seq(0,0),"EP0 status must remain available while addressed")
      h.write(5,9,1)
      rejected(h,h.setupBytes(0x02,3,0,0,0))
      rejected(h,h.setupBytes(0x02,3,0,0x03,0))
      rejected(h,h.setupBytes(0x02,3,1,0x81,0))
      rejected(h,h.setupBytes(0x00,3,1,0,0))
    }
  }

  test("halted IN and OUT endpoints STALL independently, report status and recover") {
    simulate(new UsbWireBench) { d=>
      val h=new UsbWireHost(d);h.initialize();h.write(0,5,5);h.write(5,9,1)
      for(endpoint<-Seq(0x01,0x81,0x82)) assert(status(h,endpoint)==Seq(0,0))
      h.token(h.IN,5,2);assert(h.receive()._1==h.NAK,"idle interrupt endpoint must NAK")
      h.idle(4)

      feature(h,3,0x81)
      assert(status(h,0x81)==Seq(1,0));assert(status(h,0x01)==Seq(0,0));assert(status(h,0x82)==Seq(0,0))
      h.enqueue(Seq(1,2,3))
      h.token(h.IN,5,1);assert(h.receive()._1==h.STALL,"halted IN must STALL");h.idle(10)
      out(h,d,h.DATA0,Seq(0x11,0x22),h.ACK)
      assert(h.drain(2)==Seq(0x11,0x22),"IN halt must not block the OUT direction")

      feature(h,3,0x01)
      assert(status(h,0x01)==Seq(1,0))
      out(h,d,h.DATA1,Seq(0x33,0x44),h.STALL)
      h.idle(40);assert(!h.bool(d.rxValid),"halted OUT must not publish bytes")
      out(h,d,h.DATA1,Seq(0x33,0x44),h.STALL)
      h.idle(40);assert(!h.bool(d.rxValid),"retry to halted OUT must not publish bytes")

      feature(h,1,0x01)
      assert(status(h,0x01)==Seq(0,0));assert(status(h,0x81)==Seq(1,0),"OUT clear must not clear IN halt")
      out(h,d,h.DATA0,Seq(0x55,0x66),h.ACK)
      assert(h.drain(2)==Seq(0x55,0x66),"OUT data after clear-halt")

      feature(h,1,0x81);assert(status(h,0x81)==Seq(0,0))
      h.enqueue(Seq(7,8,9))
      h.token(h.IN,5,1);assert(h.receive()==(h.DATA0,Seq(7,8,9)),"IN after clear-halt restarts at DATA0")
      h.idle(2);h.packet(h.ACK);h.idle(20)

      feature(h,3,0x82)
      assert(status(h,0x82)==Seq(1,0))
      h.token(h.IN,5,2);assert(h.receive()._1==h.STALL,"halted interrupt IN must STALL");h.idle(10)
      feature(h,1,0x82)
      h.token(h.IN,5,2);assert(h.receive()._1==h.NAK,"cleared interrupt IN must NAK");h.idle(10)
    }
  }

  test("SET_INTERFACE alternate 0 resets endpoint state; other alternates and interfaces are rejected") {
    simulate(new UsbWireBench) { d=>
      val h=new UsbWireHost(d);h.initialize();h.write(0,5,5);h.write(5,9,1)
      feature(h,3,0x81);feature(h,3,0x01);feature(h,3,0x82)
      h.setup(5,h.setupBytes(0x01,11,0,1,0));h.statusWrite(5)
      assert(status(h,0x81)==Seq(0,0));assert(status(h,0x01)==Seq(0,0));assert(status(h,0x82)==Seq(1,0),"interface 0 halt must survive interface 1 reset")
      h.setup(5,h.setupBytes(0x01,11,0,0,0));h.statusWrite(5)
      assert(status(h,0x82)==Seq(0,0))
      assert(h.read(5,10,0,1,kind=0x81,index=1)==Seq(0))
      rejected(h,h.setupBytes(0x01,11,1,1,0))
      rejected(h,h.setupBytes(0x01,11,0,2,0))
      rejected(h,h.setupBytes(0x21,11,0,1,0))
      out(h,d,h.DATA0,Seq(0xa1),h.ACK);assert(h.drain(1)==Seq(0xa1))
    }
  }

  test("SET_CONFIGURATION and USB reset clear Halt") {
    simulate(new UsbWireBench) { d=>
      val h=new UsbWireHost(d);h.initialize();h.write(0,5,5);h.write(5,9,1)
      feature(h,3,0x81);feature(h,3,0x01);feature(h,3,0x82)
      h.write(5,9,1)
      for(endpoint<-Seq(0x01,0x81,0x82)) assert(status(h,endpoint)==Seq(0,0),s"configuration left endpoint $endpoint halted")
      feature(h,3,0x81);feature(h,3,0x01)
      h.busReset();h.write(0,5,5);h.write(5,9,1)
      for(endpoint<-Seq(0x01,0x81,0x82)) assert(status(h,endpoint)==Seq(0,0),s"bus reset left endpoint $endpoint halted")
      out(h,d,h.DATA0,Seq(0x5a),h.ACK);assert(h.drain(1)==Seq(0x5a))
    }
  }
}
