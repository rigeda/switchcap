-- rigeda component (rigeda library format)
return {
	default = "symbol",
	description = "Capacitor (switched capacitor library)",
	pins = {
		{
			name = "1",
			number = "1",
			port = "1",
			type = "passive",
		},
		{
			name = "2",
			number = "2",
			port = "2",
			type = "passive",
		},
	},
	prefix = "C",
	properties = {
		{
			default = "1p",
			description = "Capacitance (1p, 0.5p, 100f, 2e-12)",
			name = "VALUE",
			visible = true,
		},
		{
			default = "",
			description = "Initial voltage",
			name = "IC",
		},
	},
	representations = {
		{
			file = "symbol.dia",
			name = "symbol",
		},
	},
}
