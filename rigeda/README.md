# switchcap for rigeda

Draw a switched capacitor circuit in [rigeda](https://github.com/rigeda/rigeda) and analyse it with switchcap. switchcap
works from the charges on the capacitors, one clock phase at a time. It needs no SPICE: the parts are ideal, and each
phase ends with its charge fully settled.

This folder has three parts:

* `library/`: the rigeda library of the parts switchcap understands, and only those.
* `plugin/`: the rigeda plugin that turns the schematic into switchcap's circuit and runs the analyses.
* `test.lua`: the tests.

## Setting up

The Windows and Linux packages of rigeda come with switchcap set up: the plugin is loaded and the project manager
offers its library, so steps 1 and 2 are done (placing a part from the library adds it to the project). With rigeda
from its source:

1. In rigeda, open Tools > Plugin manager and add the folder `switchcap/rigeda/plugin` with the name `switchcap`.
   You can also add it in the configuration: `{name = "switchcap", path = ".../switchcap/rigeda/plugin"}`. The
   waveform viewer plugin (`waves`) shows the results.
2. Add the library `switchcap/rigeda/library` to the project. Its name must be `switchcap`, or the plugin's setting
   `library` must name it.
3. Draw the circuit with the library's parts only. Place an analysis part: SCAC for the frequency response, SCTRAN
   for the transient, or both.
4. Run Tools > Switched capacitor > Simulate. The analysis runs in the background, and the status bar shows its
   progress. Tools > Stop background jobs ends it. When it finishes, the waveform viewer shows the result. Problems
   with the circuit go to the log as warnings, and nothing runs until they are fixed.

## How a circuit is analysed

### Clock phases

The clock has phases 1, 2 ... N, which run in that order and then repeat. N is the highest phase any switch names.
A phase that no switch names still exists: in it every switch is open.

The phases are ideal and do not overlap. Each one lasts 1/(N·FS): with two phases and FS = 1 MHz, phase 1 runs from
0 to 0.5 µs and phase 2 from 0.5 µs to 1 µs. At the start of a phase its switches close, and the charge moves
between the capacitors at once. The voltages in a phase are the ones the charge settles to, and they hold until the
next phase.

For each phase, the plugin joins the nets connected by that phase's closed switches into one node. Each capacitor
then sits between two nodes, which can be different in each phase.

### Which nets are held

* **Ground** is held at 0 V. The ground net is the net of a GND part, or a net named `0` or `GND`.
* **The input**, the + pin of VIN, is driven by the source: the test tone in an AC analysis, the TRAN waveform in a
  transient.
* **Each op-amp's - input** is a virtual ground. The op-amp's output takes whatever voltage holds the - input at the
  voltage of its + input. The op-amp is ideal and always in negative feedback.

All the other nodes float: their voltages follow from the charge on their capacitors.

### Reset switches

A switch can join an op-amp's output to its own - input, to reset the integrator. In that phase the node is held at
the voltage of the op-amp's + input, which is ground or the input. Any other join of held nets is reported as a
problem, because those nets would have to hold different voltages. Examples are an output joined to ground, two
outputs joined together, or the input joined to ground.

## The parts

### C: capacitor

| Property | Default | What it is |
|---|---|---|
| VALUE | `1p` | The capacitance: `1p`, `0.5p`, `100f`, `2e-12` |
| IC | empty | The initial voltage, pin 1 minus pin 2 (empty: 0 V) |

### SW: switch

| Property | Default | What it is |
|---|---|---|
| PHASE | `1` | The clock phases the switch is closed in: `1`, `2`, or a list such as `1,3`. It is open in the others |

The highest PHASE of all the switches sets the number of clock phases.

### OPAMP: ideal op-amp

It has no properties. Its pins are `-`, `+` and `OUT`. Its + input must go to ground, or to the input net (VIN's +
pin). Its - input and output must both be connected.

### GND: ground

Its net is the ground net `0`, unless a label gives the net another name. A net named `0` or `GND` is ground too,
without a GND part.

### VIN: the input

Every analysis needs exactly one VIN. Its + pin is the input node and its - pin must go to ground. It has one
property, TRAN, which only the transient uses.

| Property | Default | What it is |
|---|---|---|
| TRAN | empty | The input waveform in a transient (below). Empty: a 1 V step at t = 0 |

**In an AC analysis VIN needs no settings.** The analysis puts its own test tone on VIN's + node, one frequency at a
time, and ignores TRAN. The circuit is linear, so the size of the tone does not matter. This is why a VIN with
nothing set works in the AC example.

**In a transient,** TRAN is the input voltage over time. It can be:

| TRAN | The input |
|---|---|
| empty | A 1 V step at t = 0 |
| `0.5` | 0.5 V throughout (DC) |
| `SIN(VO VA FREQ TD THETA PHASE)` | A sine: offset VO, amplitude VA, FREQ in Hz, delay TD, damping THETA (1/s), PHASE in degrees |
| `PULSE(V1 V2 TD TR TF PW PER)` | From V1 to V2 after TD, rising in TR, staying for PW, falling in TF, repeating every PER |
| `PWL(T1 V1 T2 V2 ...)` | Straight lines between the points (V1 before T1, the last value after the last point) |
| `EXP(V1 V2 TD1 TAU1 TD2 TAU2)` | From V1 towards V2 from TD1 with time constant TAU1, and back to V1 from TD2 with TAU2 |
| a Lua expression | Any expression of `t` with the math functions, such as `0.5*sin(2*pi*1e3*t)` or `t < 10e-6 and 0 or 1` |

The arguments are separated by spaces or commas and can take suffixes: `1k`, `5u`, `400k`, `1meg`. Arguments left
out at the end are 0, except that EXP's time constants are 1 s, a PULSE without PW stays at V2, and a PULSE without
PER does not repeat.

In a Lua expression, `t` is the time in seconds, `n` is the time in clock periods (0, 0.5, 1, 1.5 ... with two
phases), and `fs` is the clock frequency (nil without FS). All of math's functions can be used without `math.` (sin, cos, exp, pi,
floor ...).

The input is read once per phase, at the start of the phase, and holds through it. Without FS on the SCTRAN, the time
is counted in clock periods: `t` and `n` are then the same, and a SIN's FREQ is in cycles per clock period. Like any
sampled system, the circuit cannot tell an input above FS/2 from its alias below FS/2.

### SCAC: the AC analysis

The frequency response from VIN's + pin to the OUT net.

| Property | Default | What it is |
|---|---|---|
| OUT | `out` | The output net: an op-amp's output, or any other net with a capacitor on it |
| FS | empty | The clock frequency in Hz. Empty: the frequencies are shown as f/fs |
| FSTART | `0.001` | The first frequency, as f/fs (below 0.5) |
| FSTOP | `0.5` | The last frequency, as f/fs (0.5 at most) |
| PPD | `20` | Points per decade |
| FREQS | empty | More frequencies to measure, as f/fs, such as `0.4`, separated by commas or spaces |
| NSETTLE | `1000` | Clock phases to run before measuring, so that the start-up transient dies out |
| PHASE | `1` | The clock phase the output and the input are read in |

How each frequency is measured: the test tone goes on the input, and the circuit runs for NSETTLE phases. Then it
runs for ten cycles of the tone, reading the output and the input once per clock period, in the phase PHASE. The
response is the ratio of the output's component at that frequency to the input's: magnitude and phase.

The sweep's frequencies are rounded to fs/integer (0.001, 0.00112 ... 0.25, 0.333, 0.5 as f/fs), so that the tone
repeats after a whole number of clock periods. Near fs/2 the points are therefore sparse. FREQS adds other
frequencies, such as 0.4, which repeats every 5 periods. They join the sweep in order.

A low frequency takes long, because ten cycles of the tone are many clock periods: at f/fs = 0.001 that is 10000
periods. To speed up a slow sweep, raise FSTART or lower PPD. NSETTLE counts phases, not periods: with two phases,
1000 is 500 clock periods. If the response at its lowest values looks noisy, raise NSETTLE.

### SCTRAN: the transient

The voltage of every net over time, as the input follows VIN's TRAN.

| Property | Default | What it is |
|---|---|---|
| FS | empty | The clock frequency in Hz. Empty: the time is in clock periods |
| PERIODS | `100` | The clock periods to run |
| NETS | empty | The nets to keep, separated by commas or spaces. Empty: all of them (except ground), the input first |
| PHASE | empty | Show each net only as it is in this phase, held for the whole clock period. Empty: every phase |

The circuit starts with every capacitor at its IC (0 V without one). Each net's voltage is a step per phase: the
value it settles to in the phase, held to the end of the phase. A net that is on no capacitor in a phase keeps its
last value there.

A schematic uses one SCAC and one SCTRAN. If it has more of either, only one of them is used, so keep one of each.

## Reading the output in one phase or the other

A switched capacitor output is usually valid in only one phase. For example, an integrator's output is settled in
phase 1, while in phase 2 it might be reset or still moving. You choose the phase as follows:

* **AC:** set the SCAC's PHASE. The response with PHASE = 1 is the transfer function of the output as it is in phase 1,
  measured against the input as it is in phase 1. With PHASE = 2, both are read in phase 2. The two can differ in
  magnitude as well as in phase. The output net must be a node in that phase: a net that is only on open switches
  then has no voltage, and the analysis reports it.
* **Transient:** set the SCTRAN's PHASE. Each net then shows one value per clock period, as a sample-and-hold
  after that phase would see it. Leave PHASE empty to see every phase's step.

To see both phases of a net in one plot, run the transient with PHASE empty and pick the samples out in the
Lua terminal. Each phase has two points, its start and its end:

```lua
local w = rigeda.waves
-- the samples of net in phase p (of np phases), each held for a clock period
local function inPhase(net, p, np)
  return function(get)
    local v, t = get(net)
    local x, y = {}, {}
    for i = 2*(p - 1) + 1, #v, 2*np do
      x[#x + 1], y[#y + 1] = t[i], v[i]
      x[#x + 1], y[#y + 1] = t[i] + np*(t[i + 1] - t[i]), v[i]
    end
    return x, y
  end
end
w.add("N5 in phase 1", {plot = "tran", compute = inPhase("N5", 1, 2)})
w.add("N5 in phase 2", {plot = "tran", compute = inPhase("N5", 2, 2), strip = 2})
```

Curves added with `compute` are worked out again after each new simulation.

## The results

The results go to the waveform viewer, as an ngspice simulation's do:

* **AC:** a plot of kind `ac` with the signal `v(<OUT>)`, as complex values. The viewer shows it in dB on a log
  frequency axis; AC values in the side panel switches to phase, magnitude and so on. The x axis is in Hz with FS,
  else in f/fs.
* **Transient:** a plot of kind `tran` with a signal `v(<net>)` for each net kept. The x axis is in seconds with FS,
  else in clock periods.

From the Lua terminal:

```lua
local sc = rigeda.plugins.get("switchcap")
local res = sc.analyse()               -- the AC analysis of the open schematic
local v, f = res:plot("ac"):get("N5")  -- v[i] = {re, im} at frequency f[i]
local tr = sc.transient()              -- the transient
local vt, t = tr:plot("tran"):get("N5")
local states, nodeV, info = sc.circuit(nil, "tran")   -- the circuit switchcap is given, to look at
print(info.phases, info.netNode[1].N3)                 -- the phases; the node of net N3 in phase 1
```

`switchcap.analyse()` and `switchcap.transient()` run in the foreground (the window waits).
`switchcap.start()` runs them in the background, as the menu does. The [API](#api) below lists every function.

## Problems it reports

| The message | What to do |
|---|---|
| `X is not a part of the switchcap library: left out` | Use only this library's parts |
| `C1: no capacitance` | Give VALUE a capacitance above 0 |
| `S1: no clock phase (PHASE)` | Give PHASE one or more phase numbers |
| `No input: place a VIN` / `Several inputs (VIN)` | Have exactly one VIN |
| `V1: its - pin should go to ground` | Wire VIN's - pin to ground |
| `U1: its + input should go to ground (or to the input)` | The op-amp's + input can only be at ground or at the input |
| `U1: its - input and output must be connected` | Wire both |
| `Phase 2 joins ...: they would hold different voltages` | That phase's switches join held nets (ground, the input, op-amp outputs). Only an output may be joined to its own - input |
| `The output net X is on no capacitor or op-amp` | Check SCAC's OUT: the net names are case sensitive |
| `The output X is not a node in state 2` | OUT has no voltage in the phase SCAC reads it in. Change PHASE, or take OUT where a capacitor holds it |
| `SCAC: FREQS ...`, `SCAC: PHASE ...`, `SCTRAN: PHASE ...`, `SCTRAN: PERIODS ...`, `SCTRAN: the net X ...` | Fix that property |
| `VIN TRAN: ...` | TRAN is not a form above or not a valid Lua expression |

## What it does not model

The parts are ideal: the op-amps have infinite gain and bandwidth and no offset, the switches have no resistance and
no charge injection, and the capacitors have no parasitics. There are no resistors, no noise and no fully
differential circuits. There is one input. Each phase ends with the charge fully settled, so the length of a phase only
sets the time axis.

## Examples

`test/biquad` (in the switchcap folder) is a rigeda project:

* `biquad`: the biquad low-pass filter of filter.lua, wired with this library. Its nets are named as in filter.lua
  (N1 to N5) and it has an SCAC at a 1 MHz clock with OUT = N5. Its V1 has no settings.
* `biquad_tran`: the same filter with 0.6p switched capacitors (the corner at fs/20) and an SCTRAN: 400 clock
  periods at 1 MHz, keeping N1 and N5, with a sine from V1's TRAN.

Open one and run Tools > Switched capacitor > Simulate.

## Tests

From this folder, with rigeda beside switchcap: `lua test.lua` (or `lua test.lua <rigeda folder>`). They check that:

* the biquad drawn with the library gives the same response as switchcap on the states written by hand;
* the response follows the circuit's transfer function, derived from the charges, over the whole band:
  H(z) = -K1·K5·z / (K6·(z - 1)·(z - 1 + K5) + K4·K5·z);
* the transient follows the charge equations, in the foreground and in the background;
* the reset switches, FREQS, PHASE and the problems reported all behave as described.

`makelib.lua` makes the library's components (with rigeda's `tools/symbols.lua`); `library/library.lua` is written by
hand.

<!-- API -->

## API

Made from the comments in the source (the same text `help("switchcap")` shows in the Lua terminal) by rigeda's `tools/pluginreadme.lua`.

```lua
local switchcap = rigeda.plugins.get("switchcap")
```

* `switchcap.analyse([sch])`: runs the AC analysis: the results (as the ngspice plugin's: plots, plot(kind), Plot:get) or nil and the problems
* `switchcap.circuit([sch][, kind])`: switchcap's states, nodeV and {input=, output=, phases=, settings=, netNode=, wave=}, or nil and the problems. kind: "ac" (default: needs an SCAC) or "tran" (needs an SCTRAN). netNode[phase][net]: the node of a net in a phase; wave: VIN's TRAN text
* `switchcap.describe(sch, kind)`: The plain data of an analysis (core.lua's desc), or nil and the problems
* `switchcap.kinds(sch)`: The analyses the schematic asks for: "ac" for an SCAC part, "tran" for an SCTRAN part
* `switchcap.simulate([sch])`: runs every analysis the schematic has (SCAC, SCTRAN): the results (one plot each), or nil and the problems
* `switchcap.start([kind][, sch][, onDone])`: runs in the background (rigeda.jobs: the window stays live, the status bar shows the progress, Tools > Stop background jobs ends it) the analysis kind ("ac" or "tran"), or without kind every analysis the schematic has: the job, or nil and the problems. onDone(results) or onDone(nil, problems). Tools > Switched capacitor > Simulate uses it
* `switchcap.transient([sch])`: runs the transient analysis: the results (a "tran" plot) or nil and the problems
* `switchcap.value(text)`: a number from a value: 1p, 0.5p, 100f, 2e-12, 1meg
* `switchcap.waveform(text)`: The function of time t (and n, the clock period, and fs) of a TRAN text, or nil and the problem. Empty: a 1 V step at t = 0. A value, SIN, PULSE, PWL, EXP, or a Lua expression of t with the math functions (sin, pi ...)
