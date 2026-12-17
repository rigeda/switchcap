-- rigeda component (rigeda library format)
return {
	default = "symbol",
	description = "The input of the analysis: its + pin is the input node (the test tone), its - pin goes to ground",
	pins = {
		{
			name = "+",
			number = "1",
			port = "P",
			type = "passive",
		},
		{
			name = "-",
			number = "2",
			port = "N",
			type = "passive",
		},
	},
	prefix = "V",
	properties = {},
	representations = {
		{
			file = "symbol.dia",
			name = "symbol",
		},
	},
}
