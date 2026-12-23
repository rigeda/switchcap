-- rigeda component (rigeda library format)
return {
	default = "symbol",
	description = "Switched capacitor AC analysis: the output net, the clock and the sweep",
	pins = {},
	prefix = "#SC",
	properties = {
		{
			default = "out",
			description = "The output net",
			name = "OUT",
			visible = true,
		},
		{
			default = "",
			description = "Clock frequency in Hz (empty: the frequencies are given as f/fs)",
			name = "FS",
			visible = true,
		},
		{
			default = "0.001",
			description = "First frequency, as f/fs (below 0.5)",
			name = "FSTART",
		},
		{
			default = "0.5",
			description = "Last frequency, as f/fs (0.5 at most)",
			name = "FSTOP",
		},
		{
			default = "20",
			description = "Points per decade",
			name = "PPD",
		},
		{
			default = "",
			description = "More frequencies to measure, as f/fs, such as 0.4 (the sweep's are fs/integer)",
			name = "FREQS",
		},
		{
			default = "1000",
			description = "Clock states to let the circuit settle before measuring",
			name = "NSETTLE",
		},
		{
			default = "1",
			description = "The clock phase the output (and the input) is read in, once per clock period",
			name = "PHASE",
		},
	},
	representations = {
		{
			file = "symbol.dia",
			name = "symbol",
		},
	},
}
