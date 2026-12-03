#[
=====================================================================
 pcf8574.nim — Native Nim driver for the PCF8574 / PCF8574A
               8-bit quasi-bidirectional I/O expander
=====================================================================
 Description : Read and write single bits or whole bytes on a
               PCF8574 / PCF8574A. Keeps a shadow copy of the output
               latch, supports active-low (inverted) logic, input pins
               protection, bus error reporting and optional timeouts.
 Target      : Raspberry Pi Pico / Pico 2 (RP2040, RP2350)
 Depends     : picostdlib >= 0.4.0 (pico/stdio, pico/time, hardware/gpio,
               hardware/i2c)
 Bus         : I2C, up to 100 kHz (standard mode)
               PCF8574  address 0x20..0x27 (A2 A1 A0)
               PCF8574A address 0x38..0x3F (A2 A1 A0)
 Datasheet   : https://www.ti.com/lit/ds/symlink/pcf8574.pdf
               https://www.nxp.com/docs/en/data-sheet/PCF8574_PCF8574A.pdf
 Version     : 2.1.0
 Tested      : Nim 2.2.6, picostdlib (experimental branch)
 Author      : Martin Andrea (Martinix75)
               https://github.com/Martinix75/Raspberry_Pico/tree/main/Libs/pcf8574
---------------------------------------------------------------------
 The MIT License (MIT)

 Copyright (c) 2022-2026 Martin Andrea (Martinix75)

 Permission is hereby granted, free of charge, to any person obtaining
 a copy of this software and associated documentation files (the
 "Software"), to deal in the Software without restriction, including
 without limitation the rights to use, copy, modify, merge, publish,
 distribute, sublicense, and/or sell copies of the Software, and to
 permit persons to whom the Software is furnished to do so, subject to
 the following conditions:

 The above copyright notice and this permission notice shall be
 included in all copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
 EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
 MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
 NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE
 LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
 OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
 WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
=====================================================================
]#

import picostdlib
import picostdlib/pico/[stdio, time]
import picostdlib/hardware/[gpio, i2c]

const
  pcf8574Ver* = "2.1.0" # bug fix shadow/writeBit/readByte/setLow-High, Nim 2.x  # [~]
  p0*: byte = 0x01 #create a bit mask
  p1*: byte = p0 shl 1
  p2*: byte = p0 shl 2
  p3*: byte = p0 shl 3
  p4*: byte = p0 shl 4
  p5*: byte = p0 shl 5
  p6*: byte = p0 shl 6
  p7*: byte = p0 shl 7
  pAll*: byte = 0xFF # all the pins                                   # [+]

type
  Pcf8574* = object #creates the pcf8574 object
    expAdd: uint8
    blockk: ptr I2cInst
    data: byte       # shadow: physical value of the output latch       # [~]
    inMask: byte     # pins used as inputs, always written at 1         # [+]
    inverted: bool   # true = active-low logic for writes               # [+]
    timeoutUs: uint32 # I2C timeout in us, 0 = blocking calls           # [+]

func bitMask*(pin: range[0..7]): byte {.inline.} =                      # [+]
  ## Returns the mask of pin `pin` (0..7): bitMask(3) == p3.            # [+]
  result = 1'u8 shl pin                                                 # [+]

proc busWrite(self: var Pcf8574; value: byte): bool =                   # [+]
  self.data = value or self.inMask                                      # [+]
  let res =                                                             # [+]
    if self.timeoutUs == 0:                                             # [+]
      writeBlocking(self.blockk, self.expAdd.I2cAddress, addr self.data, 1, false) # [+]
    else:                                                               # [+]
      writeTimeoutUs(self.blockk, self.expAdd.I2cAddress, addr self.data, 1, false, # [+]
                     self.timeoutUs.cuint)                              # [+]
  result = res == 1                                                     # [+]

proc busRead(self: Pcf8574; value: var byte): bool =                    # [+]
  let res =                                                             # [+]
    if self.timeoutUs == 0:                                             # [+]
      readBlocking(self.blockk, self.expAdd.I2cAddress, addr value, 1, false) # [+]
    else:                                                               # [+]
      readTimeoutUs(self.blockk, self.expAdd.I2cAddress, addr value, 1, false, # [+]
                    self.timeoutUs.cuint)                               # [+]
  result = res == 1                                                     # [+]

proc writeByte*(self: var Pcf8574; data: byte; inverse: bool): bool {.discardable.} = # [~]
  ## Writes the whole port; `inverse` = true writes `not data`.         # [~]
  ## Returns false if the chip did not answer.                          # [~]
  result = self.busWrite(if inverse: not data else: data)               # [~]

proc writeByte*(self: var Pcf8574; data: byte): bool {.discardable.} =  # [+]
  ## Writes the whole port using the polarity chosen in initExpander.   # [+]
  result = self.writeByte(data, self.inverted)                          # [+]

proc writeBit*(self: var Pcf8574, pin: uint8, value: bool): bool {.discardable.} = # [~]
  ## Turns on/off the pin(s) in the mask `pin` (p0..p7, or p0 or p3...). # [~]
  ## The other pins are not touched.                                    # [~]
  if value xor self.inverted: # true -> the pin must go HIGH            # [~]
    result = self.busWrite(self.data or pin)                            # [~]
  else:                                                                 # [~]
    result = self.busWrite(self.data and not pin)                       # [~]

proc toggleBit*(self: var Pcf8574, pin: uint8): bool {.discardable.} =  # [+]
  ## Inverts the state of the pin(s) in the mask `pin`.                 # [+]
  result = self.busWrite(self.data xor pin)                             # [+]

proc tryReadByte*(self: Pcf8574; value: var byte): bool =               # [+]
  ## Reads the real level of the 8 pins in `value`.                    # [+]
  ## Returns false (and value = 0) if the chip did not answer.          # [+]
  result = self.busRead(value)                                          # [+]
  if not result: value = 0                                              # [+]

proc readByte*(self: Pcf8574): byte =                                   # [~]
  ## Reads the real level of the 8 pins (0 if the chip did not answer). # [~]
  discard self.tryReadByte(result)                                      # [~]

proc readBit*(self: Pcf8574; pin: uint8): bool =                        # [~]
  ## True if (at least one of) the pin(s) in `pin` is HIGH.             # [+]
  let bitValue: byte = self.readByte()
  result = (bitValue and pin) != 0                                      # [~]

proc setLow*(self: var Pcf8574): bool {.discardable.} = #set data 0x00 all 0 # [~]
  result = self.busWrite(0x00)                                          # [~]

proc setHigh*(self: var Pcf8574): bool {.discardable.} = #set data 0xff all 1 # [~]
  result = self.busWrite(0xFF)                                          # [~]

proc setInput*(self: var Pcf8574; pins: byte): bool {.discardable.} =   # [+]
  ## Declares the pins in the mask `pins` as inputs: they are written   # [+]
  ## at 1 now and kept at 1 by every following write.                   # [+]
  self.inMask = self.inMask or pins                                     # [+]
  result = self.busWrite(self.data)                                     # [+]

proc setOutput*(self: var Pcf8574; pins: byte) {.inline.} =             # [+]
  ## The pins in the mask `pins` go back to being outputs               # [+]
  ## (their level changes at the next write).                           # [+]
  self.inMask = self.inMask and not pins                                # [+]

proc isConnected*(self: Pcf8574): bool =                                # [+]
  ## True if the chip answers at its address (1 byte read).             # [+]
  var dummy: byte                                                       # [+]
  result = self.busRead(dummy)                                          # [+]

func latch*(self: Pcf8574): byte {.inline.} =                           # [+]
  ## Last value written on the port (physical levels, no I2C traffic).  # [+]
  result = self.data                                                    # [+]

proc initExpander*(blokk: ptr I2cInst; expAdd: uint8 = 0x20;            # [~]
                   inverted = true; timeoutUs: uint32 = 0): Pcf8574 =   # [~]
  ## `inverted` = true: active-low writes (default, as in 2.0.0).       # [+]
  ## `timeoutUs` > 0: I2C calls give up after this time.                # [+]
  result = Pcf8574(blockk: blokk, expAdd: expAdd, data: 0xFF,           # [~]
                   inverted: inverted, timeoutUs: timeoutUs)            # [~]

when isMainModule:
  stdioInitAll()
  const sda = 2.Gpio
  const scl = 3.Gpio
  discard init(i2c1, 100_000)                                           # [~]
  sda.setFunction(I2C); sda.pullUp()
  scl.setFunction(I2C); scl.pullUp()
  var exp = initExpander(blokk = i2c1, expAdd = 0x20)                   # [+]
  while not exp.isConnected():                                          # [+]
    echo "PCF8574 not found at 0x20"                                    # [+]
    sleepMs(1000)                                                       # [+]
  exp.setHigh() # known state: all pins high (LEDs off)                 # [+]

  let timeSl: uint32 = 200
  var superCar: uint8 = 0x01
  while true:
    for _ in countup(0,6):
      exp.writeByte(superCar)
      superCar = superCar shl 1
      sleepMs(timeSl)
    for _ in countup(0,6):
      exp.writeByte(superCar)
      superCar = superCar shr 1
      sleepMs(timeSl)
