# switchcap

Switched capacitor circuit simulation in Lua, from the charges: no SPICE. A circuit is given as its states (one per
clock phase: the capacitors and the nodes they join) and node rules (inputs, ground, op-amp virtual grounds).
`src/switchcap.lua` has:

* `sim(states, nodeV, N, cfg, hook)`: the transient, clock phase by clock phase: every node's and capacitor's
  voltage;
* `freqResp(states, nodeV, inp, out, Nsettle, inik, fink, ppd, ...)`: the frequency response (magnitude and phase
  from f/fs = inik to fink). out is a node, or a table of the output's node in each state; nodeV is left as it
  was (the test tone goes on a copy).

## In rigeda

The `rigeda` folder makes switchcap a part of the [rigeda](https://github.com/rigeda/rigeda) schematic editor: draw
the circuit with its library (capacitors, switches with their clock phases, ideal op-amps, the input) and run its
AC and transient analyses from the Tools menu or over MCP. [rigeda/README.md](rigeda/README.md) is the guide: setting
up, the parts and their properties, the input source, the analyses, reading the output in a chosen clock phase, the
results and the problems reported.

`test/biquad` is a rigeda project: a switched capacitor biquad low-pass filter, wired and ready to analyse. Its
schematic `biquad` has the AC analysis; `biquad_tran` is the same filter with 0.6p switched capacitors (its corner
at fs/20) and a sine input at a 1 MHz clock, for the transient: input and output step with the clock.

## Tests

* `rigeda/test.lua` (with rigeda beside switchcap): `cd rigeda`, then `lua test.lua`.
* `test/*.lua`: the first tests of the module.

## License

MIT (see `LICENSE`).
