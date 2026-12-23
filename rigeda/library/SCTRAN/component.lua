-- rigeda component (rigeda library format)
return {
	default = "symbol",
	description = "Switched capacitor transient analysis: the clock, the clock periods to run and the nets to keep",
	pins = {},
	prefix = "#SC",
	properties = {
		{
			default = "",
			description = "Clock frequency in Hz (empty: the time is in clock periods)",
			name = "FS",
			visible = true,
		},
		{
			default = "100",
			description = "Clock periods to run",
			name = "PERIODS",
			visible = true,
		},
		{
			default = "",
			description = "The nets to keep, separated by commas or spaces (empty: all)",
			name = "NETS",
		},
		{
			default = "",
			description = "Show the nets as they are in this clock phase only, held through the clock period (a sampled output; empty: every phase)",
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
