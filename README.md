# pcf8574 — Native Nim driver for the PCF8574 / PCF8574A I/O expander

A small, dependency-free (besides [picostdlib](https://github.com/Martinix75/picostdlib)) Nim driver for the
**PCF8574 / PCF8574A** 8-bit quasi-bidirectional I/O expander, for the
**Raspberry Pi Pico / Pico 2** (RP2040, RP2350).

- Read and write single pins or the whole port
- Active-low (inverted) or active-high logic, selectable per device
- Safe mixing of inputs and outputs on the same chip
- Bus error reporting (ACK check) and optional I2C timeout
- No floating point, no heap allocation, no `ref`

| | |
|---|---|
| **Version** | 2.1.0 |
| **Target** | RP2040 / RP2350 |
| **Depends** | picostdlib >= 0.4.0 |
| **Bus** | I2C, up to 100 kHz |
| **Tested** | Nim 2.2.6, Raspberry Pi Pico (RP2040): hardware test 43/43 OK |
| **License** | MIT |

---

## Hardware

| Chip | Address range (A2 A1 A0) |
|---|---|
| PCF8574  | `0x20` … `0x27` |
| PCF8574A | `0x38` … `0x3F` |

Typical wiring (I2C1 on GP2/GP3, as in the example):

```
Pico GP2 (SDA) ──── SDA  PCF8574
Pico GP3 (SCL) ──── SCL  PCF8574
3V3            ──── VDD
GND            ──── VSS, A0, A1, A2   (address 0x20)
```

External 4.7 kΩ pull-ups on SDA and SCL are recommended; the Pico internal
pull-ups (~50 kΩ) are fine only for short wires and slow buses.

### How the PCF8574 pins work (important)

The PCF8574 has **no direction register**. Each pin is *quasi-bidirectional*:

- writing **0** drives the pin strongly **LOW** (it can sink ~25 mA, ideal for an LED to VCC);
- writing **1** leaves the pin **HIGH** through a weak current source (~100 µA):
  it can be pulled low from outside, so it works as an **input**.

So: **a pin used as an input must always be written at 1.** This driver
does it for you once you declare the pin with `setInput`.

---

## Installation

Copy `pcf8574.nim` into your project (e.g. in `src/`) and import it:

```nim
import pcf8574
```

---

## Quick start

```nim
import picostdlib
import picostdlib/pico/[stdio, time]
import picostdlib/hardware/[gpio, i2c]
import pcf8574

stdioInitAll()

# I2C bus first
discard init(i2c1, 100_000)
const sda = 2.Gpio
const scl = 3.Gpio
sda.setFunction(I2C); sda.pullUp()
scl.setFunction(I2C); scl.pullUp()

# then the expander
var exp = initExpander(i2c1, 0x20)
if not exp.isConnected():
  echo "PCF8574 not found!"
exp.setHigh()                 # known state: all pins high (LEDs off)

exp.writeBit(p0, on)          # LED on P0 on   (pin LOW, active-low logic)
sleepMs(500)
exp.writeBit(p0, off)         # LED on P0 off  (pin HIGH)
exp.writeBit(p1 or p2, on)    # more pins at once
exp.toggleBit(p7)             # invert P7
exp.writeByte(0b0000_1111)    # P0..P3 on, P4..P7 off
```

### Inputs and outputs on the same chip

```nim
var exp = initExpander(i2c1, 0x20)
exp.setInput(p6 or p7)        # buttons to GND on P6 and P7

exp.writeByte(0x00)           # P6 and P7 stay at 1 anyway
if not exp.readBit(p7):       # reads are real levels: LOW = button pressed
  exp.writeBit(p0, on)
```

### Pins by number

```nim
for n in 0..7:
  exp.writeBit(bitMask(n), on)
  sleepMs(100)
```

### Error checking

Every write returns `true` if the chip acknowledged. The result is
`{.discardable.}`, so you can ignore it.

```nim
if not exp.writeBit(p3, on):
  echo "I2C error"

var value: byte
if exp.tryReadByte(value):
  echo "port = ", value
```

---

## Polarity

`initExpander(..., inverted = true)` (the default) uses **active-low** logic
for writes, the natural one for the PCF8574 (load connected to VCC):

| Call | `inverted = true` (default) | `inverted = false` |
|---|---|---|
| `writeBit(p0, on)` | P0 → LOW | P0 → HIGH |
| `writeByte(0x01)` | port = `0xFE` | port = `0x01` |
| `setLow()` / `setHigh()` | always real levels | always real levels |
| `readByte()` / `readBit()` | always real levels | always real levels |

`writeByte(data, inverse)` lets you force the polarity for a single call.

---

## API

### Constants

| Name | Value | Description |
|---|---|---|
| `p0` … `p7` | `0x01` … `0x80` | pin masks |
| `pAll` | `0xFF` | all the pins |
| `pcf8574Ver` | `"2.1.0"` | library version |

### Procedures

| Procedure | Description |
|---|---|
| `initExpander(blokk, expAdd = 0x20, inverted = true, timeoutUs = 0'u32): Pcf8574` | Creates the device. No bus traffic. `timeoutUs > 0` enables I2C timeouts. |
| `isConnected(): bool` | `true` if the chip answers at its address. |
| `writeByte(data): bool` | Writes the whole port with the device polarity. |
| `writeByte(data, inverse): bool` | Writes the whole port, `inverse = true` writes `not data`. |
| `writeBit(pin, value): bool` | Turns the pin(s) in mask `pin` on/off, the others are untouched. |
| `toggleBit(pin): bool` | Inverts the pin(s) in mask `pin`. |
| `setLow(): bool` | All output pins LOW. |
| `setHigh(): bool` | All pins HIGH. |
| `readByte(): byte` | Real level of the 8 pins (`0` on bus error). |
| `tryReadByte(var value): bool` | Like `readByte`, but reports bus errors. |
| `readBit(pin): bool` | `true` if the pin (at least one, for a mask) is HIGH. |
| `setInput(pins): bool` | Declares the pins as inputs: written at 1 now and kept at 1 by every write. |
| `setOutput(pins)` | Pins back to outputs (level changes at the next write). |
| `latch(): byte` | Last value written to the port (physical levels, no I2C traffic). |
| `bitMask(n): byte` | Mask of pin number `n` (0..7): `bitMask(3) == p3`. |

All `bool` results of writes are `{.discardable.}`.

---

## Notes

- The driver keeps a *shadow* copy of the output latch, so `writeBit`
  does not need to read the chip: one write per call (one I2C byte, ~90 µs at 100 kHz).
- The chip powers up with all pins HIGH; the shadow starts at `0xFF` too.
  After a Pico reset without a power cycle, call `setHigh()` (or any write)
  to bring the chip into a known state.
- The **INT** pin (open-drain, active low) goes low when an input changes:
  connect it to a Pico GPIO with a pull-up and read the port when it falls.
  A read clears it.

---

## Changelog

### 2.1.0 (2026)
- **Fix:** `writeBit(pin, off)` wrote the complement of the whole port.
- **Fix:** `readByte` overwrote the output shadow, so after a read the input pins could end up stuck LOW.
- **Fix:** `setLow` / `setHigh` wrote the opposite levels on the bus.
- **Fix:** the shadow started at `0x00` instead of `0xFF`, so a first `writeBit` turned on every output.
- Removed floating point `log2` (slow on Cortex-M0+), `writeBit` now accepts multi-pin masks.
- New: `toggleBit`, `setInput`, `setOutput`, `isConnected`, `tryReadByte`, `latch`, `bitMask`, `pAll`.
- New: per-device polarity (`inverted`) and optional I2C timeout.
- Writes return `bool` (ACK), discardable.
- Nim 2.x: removed deprecated `unsafeAddr`.
- The library imports only `hardware/i2c` (no "imported and not used" warnings).
- Tested on hardware (RP2040), see `test_pcf8574.nim`.

### 2.0.0
- Adapted to picostdlib >= 0.4.0, object instead of `ref`.

---

## Datasheets

- TI PCF8574: <https://www.ti.com/lit/ds/symlink/pcf8574.pdf>
- NXP PCF8574 / PCF8574A: <https://www.nxp.com/docs/en/data-sheet/PCF8574_PCF8574A.pdf>

## License

MIT License — Copyright (c) 2022-2026 Martin Andrea (Martinix75).
See the header of `pcf8574.nim` for the full text.
