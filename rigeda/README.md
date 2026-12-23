# switchcap for rigeda

Switched capacitor circuits drawn in [rigeda](https://github.com/rigeda/rigeda) and analysed by switchcap: the AC
response comes from the charges, clock phase by clock phase, in moments, without a SPICE run.

* `library/`: the rigeda library of the parts switchcap understands, and only those:
  * **C** capacitor (VALUE: 1p, 0.5p, 100f, 2e-12), **SW** switch closed in the clock phases of PHASE (1, 2 or a
    list such as 1,3), **OPAMP** ideal op-amp, always in negative feedback (its - input is held at its + input's voltage by its
    output; + to ground or to the input),
    **VIN** the input (+ is the input node, - to ground; TRAN its waveform in a transient), **GND** ground,
  * **SCAC** the analysis: OUT (the output net: an op-amp's output or any other net), FS (the clock in Hz; empty: frequencies as f/fs), FSTART and
    FSTOP (as f/fs, at most 0.5), PPD (points per decade), FREQS (more frequencies as f/fs, such as 0.4: the sweep's are
    fs/integer), NSETTLE (clock states to settle),
  * **SCTRAN** the transient: FS (the clock in Hz; empty: the time is in clock periods), PERIODS (clock periods to
    run), NETS (the nets to keep; empty: all).
  * VIN's TRAN: a value (DC), `SIN(VO VA FREQ TD THETA PHASE)`, `PULSE(V1 V2 TD TR TF PW PER)`,
    `PWL(T1 V1 T2 V2 ...)`, `EXP(V1 V2 TD1 TAU1 TD2 TAU2)` (values with suffixes: 1k, 5u, 1meg), or a Lua expression
    of t with the math functions, such as `0.5*sin(2*pi*1e3*t)` (also n, the clock period, and fs). Empty: a 1 V step.
* `plugin/`: the rigeda plugin. Tools > Switched capacitor > Simulate runs the analyses the schematic's
  analysis parts ask for (SCAC, SCTRAN or both) in the background. It turns the schematic into switchcap's circuit (for each phase, the nets joined by its closed switches are one node; ground is held at 0, the input is
  driven, each op-amp's - input is a virtual ground held by its output); an SCAC runs `freqResp` and shows the
  response in rigeda's waveform viewer (in dB on a log frequency axis). A switch joining an op-amp's output to its own - input
  (a reset switch) holds that node at the + input's voltage in its phase. Joins that would hold different voltages
  (an output to ground or to another output, the input to ground) are reported.
  An SCTRAN runs switchcap's `sim` and shows the nets' voltages, one value per clock phase held through the phase.
  The status bar shows the progress; Tools > Stop background jobs ends it. `plugin/core.lua` is the computing part
  (no rigeda), which the background thread loads.
* `makelib.lua` makes the library's components (with rigeda's `tools/symbols.lua`); `library/library.lua` is
  written by hand.
* `test.lua`: the biquad of filter.lua drawn with the library gives the same response as switchcap on the states
  written by hand, and follows the circuit's transfer function (derived from the charges) over the whole band:
  H(z) = -K1*K5*z / (K6*(z - 1)*(z - 1 + K5) + K4*K5*z). Also reset switches and the problems reported.

## Use

1. In rigeda, Tools > Plugin manager > Add the folder `switchcap/rigeda/plugin` with the name `switchcap` (or in
   the configuration: `{name = "switchcap", path = ".../switchcap/rigeda/plugin"}`). The waveform viewer plugin
   (`waves`) shows the result.
2. Add the library `switchcap/rigeda/library` to the project (its name must be `switchcap`, or set the plugin's
   setting `library`).
3. Draw the circuit with the library's parts, place an SCAC (set OUT) and/or an SCTRAN, then Tools > Switched
   capacitor > Simulate.

## Tests

From this folder, with rigeda beside switchcap: `lua test.lua` (or `lua test.lua <rigeda folder>`).

## Example

`test/biquad` (in the switchcap folder) is a rigeda project with filter.lua's biquad drawn and wired with the
library, the net names as in filter.lua (N1 to N5) and an SCAC for a 1 MHz clock. Open it in rigeda and run
Tools > Switched capacitor > Simulate.

`biquad_tran` in the same project is the filter with 0.6p switched capacitors (corner at fs/20) and an SCTRAN:
a 40 kHz sine at a 1 MHz clock, 400 clock periods, N1 and N5 kept. Open it and run the same command for the
transient.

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
