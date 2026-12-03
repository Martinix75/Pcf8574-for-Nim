#[
 test_pcf8574.nim — Hardware test for pcf8574.nim 2.1.0
 Setup: PCF8574 at 0x20 on I2C1 (GP2 = SDA, GP3 = SCL),
        8 LEDs from VCC to P0..P7 (active low, as in the "supercar" example),
        optional: push button (or a jumper wire) from P7 to GND.
 Every step writes the port, then READS IT BACK from the chip and compares it
 with the expected value: with LEDs to VCC a HIGH pin reads 1, a LOW pin reads 0.
 Results (OK / KO) on stdout, one step every 0.7 s so you can watch the LEDs.
]#

import std/strutils
import picostdlib
import picostdlib/pico/[stdio, time]
import picostdlib/hardware/[gpio, i2c]
import pcf8574

const
  expAddr = 0x20'u8   # address of the real chip
  ghostAddr = 0x25'u8 # an address where NOTHING is connected (change it if needed)
  btnPin = p7         # pin with the button / jumper to GND
  stepMs = 700'u32    # pause after every step (to see the LEDs)
  btnWaitMs = 10_000  # how long to wait for the button

var okCount, koCount, skipCount: int

proc h(b: byte): string = "0x" & b.toHex

proc pass(name: string) =
  inc okCount
  echo "OK    ", name

proc fail(name, why: string) =
  inc koCount
  echo "KO    ", name, "  --> ", why

proc check(exp: Pcf8574; name: string; expected: byte) =
  ## Reads the port back from the chip and compares it with `expected`.
  let r = exp.readByte()
  let l = exp.latch()
  if r == expected and l == expected:
    pass(name & "  port=" & h(r))
  else:
    fail(name, "read=" & h(r) & " latch=" & h(l) & " expected=" & h(expected))
  sleepMs(stepMs)

proc checkBool(name: string; got, expected: bool) =
  if got == expected: pass(name & "  -> " & $got)
  else: fail(name, "got " & $got & ", expected " & $expected)

proc waitPin(exp: Pcf8574; pin: byte; level: bool; timeoutMs: int): bool =
  ## Waits until readBit(pin) == level, max timeoutMs. True if it happened.
  var t = 0
  while t < timeoutMs:
    if exp.readBit(pin) == level: return true
    sleepMs(10)
    t += 10
  result = false

# ---------------------------------------------------------------- setup
stdioInitAll()
for s in countdown(5, 1):   # time to open the serial monitor
  echo "start in ", s, " s..."
  sleepMs(1000)

discard init(i2c1, 100_000)
const sda = 2.Gpio
const scl = 3.Gpio
sda.setFunction(I2C); sda.pullUp()
scl.setFunction(I2C); scl.pullUp()

echo "\n=== pcf8574.nim ", pcf8574Ver, " hardware test ==="
var exp = initExpander(i2c1, expAddr)

# ---------------------------------------------------------------- 1 presence
echo "\n--- 1) presence"
checkBool("isConnected(" & h(expAddr) & ")", exp.isConnected(), true)
if koCount > 0:
  echo "Chip not found: check wiring and address. Test stopped."
  while true: sleepMs(1000)

# ---------------------------------------------------------------- 2 writeBit
echo "\n--- 2) writeBit on/off  (bug 2.0.0: 'off' wrote the complement of the port)"
exp.setHigh()                ; exp.check("setHigh (all LEDs off)", 0xFF)
exp.writeBit(p0, on)         ; exp.check("p0 on", 0xFE)
exp.writeBit(p3, on)         ; exp.check("p3 on", 0xF6)
exp.writeBit(p5, on)         ; exp.check("p5 on", 0xD6)
exp.writeBit(p3, off)        ; exp.check("p3 off (only P0 and P5 stay on)", 0xDE)
exp.writeBit(p3, off)        ; exp.check("p3 off again (nothing changes)", 0xDE)
exp.writeBit(p0, off)        ; exp.check("p0 off (only P5 on)", 0xDF)
exp.writeBit(p1 or p2, on)   ; exp.check("p1|p2 on (two pins at once)", 0xD9)
exp.writeBit(p1 or p2 or p5, off); exp.check("p1|p2|p5 off (all off)", 0xFF)

# ---------------------------------------------------------------- 3 toggle
echo "\n--- 3) toggleBit"
exp.toggleBit(p7)            ; exp.check("toggle p7 (on)", 0x7F)
exp.toggleBit(p7)            ; exp.check("toggle p7 (off)", 0xFF)
exp.toggleBit(p0 or p7)      ; exp.check("toggle p0|p7 (on)", 0x7E)
exp.toggleBit(pAll)          ; exp.check("toggle pAll (inverts everything)", 0x81)

# ---------------------------------------------------------------- 4 bitMask
echo "\n--- 4) bitMask(n): LEDs on one by one"
exp.setHigh()
var expected: byte = 0xFF
for n in 0..7:
  exp.writeBit(bitMask(n), on)
  expected = expected and not bitMask(n)
  exp.check("bitMask(" & $n & ") on", expected)

# ---------------------------------------------------------------- 5 writeByte
echo "\n--- 5) writeByte and polarity"
exp.writeByte(0x0F)                  ; exp.check("writeByte(0x0F) inverted -> P0..P3 on", 0xF0)
exp.writeByte(0x0F, inverse = false) ; exp.check("writeByte(0x0F, inverse=false) -> P4..P7 on", 0x0F)
exp.writeBit(p4, off)                ; exp.check("then p4 off (works on the real state)", 0x1F)

# ---------------------------------------------------------------- 6 setLow/High
echo "\n--- 6) setLow / setHigh  (bug 2.0.0: they were swapped)"
exp.setLow()                 ; exp.check("setLow (all pins LOW = all LEDs on)", 0x00)
exp.setHigh()                ; exp.check("setHigh (all pins HIGH = all LEDs off)", 0xFF)

# ---------------------------------------------------------------- 7 errors
echo "\n--- 7) return values and bus errors"
checkBool("writeBit ACK", exp.writeBit(p0, on), true)
var v: byte
checkBool("tryReadByte ACK", exp.tryReadByte(v), true)
checkBool("tryReadByte value", v == 0xFE, true)
exp.setHigh()
var ghost = initExpander(i2c1, ghostAddr)
checkBool("isConnected(" & h(ghostAddr) & ") [nothing there]", ghost.isConnected(), false)
checkBool("writeByte to " & h(ghostAddr) & " -> false", ghost.writeByte(0x00), false)
checkBool("tryReadByte from " & h(ghostAddr) & " -> false", ghost.tryReadByte(v), false)
var ghostT = initExpander(i2c1, ghostAddr, timeoutUs = 2000)
checkBool("timeout version, writeByte -> false", ghostT.writeByte(0x00), false)
var realT = initExpander(i2c1, expAddr, timeoutUs = 2000)
checkBool("timeout version on real chip -> true", realT.setHigh(), true)

# ---------------------------------------------------------------- 8 inputs
echo "\n--- 8) setInput + readBit  (bug 2.0.0: after a read the input got stuck LOW)"
exp.setInput(btnPin)
exp.setLow()                 ; exp.check("setLow with P7 input: P7 stays HIGH", 0x80)
exp.writeByte(0xFF)          ; exp.check("writeByte(0xFF) inverted: P7 stays HIGH", 0x80)
exp.setHigh()                ; exp.check("setHigh", 0xFF)

echo "\n>>> PRESS the button on P7 (or touch P7 to GND with a wire), ", btnWaitMs div 1000, " s..."
if exp.waitPin(btnPin, false, btnWaitMs):
  pass("button pressed, readBit(p7) = false")
  discard exp.readByte()     # read WHILE pressed (this broke 2.0.0)
  echo ">>> now RELEASE it..."
  if exp.waitPin(btnPin, true, btnWaitMs):
    pass("button released, readBit(p7) = true")
    exp.writeBit(p0, on)     # a write after the read...
    checkBool("after read + write, P7 still HIGH (input alive)", exp.readBit(btnPin), true)
    checkBool("latch bit 7 still 1", (exp.latch() and btnPin) != 0, true)
    echo "\n>>> 8 s demo: LED P0 follows the button"
    var t = 0
    while t < 8000:
      exp.writeBit(p0, not exp.readBit(btnPin))
      sleepMs(20)
      t += 20
  else:
    fail("button release", "P7 still LOW after " & $(btnWaitMs div 1000) & " s")
else:
  inc skipCount
  echo "SKIP  button test (no press detected)"

exp.setOutput(btnPin)
exp.setHigh()                ; exp.check("setOutput(p7) + setHigh", 0xFF)

# ---------------------------------------------------------------- result
echo "\n=== RESULT: ", okCount, " OK, ", koCount, " KO, ", skipCount, " SKIP ==="
while true:                  # final blink: slow = all OK, fast = some KO
  exp.toggleBit(pAll)
  sleepMs(if koCount == 0: 500'u32 else: 100'u32)
