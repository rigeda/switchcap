-- rigeda component (rigeda library format)
return {
	default = "symbol",
	description = "Ideal op-amp: its - input is a virtual ground held by its output; + goes to ground",
	pins = {
		{
			name = "-",
			number = "1",
			port = "N",
			type = "input",
		},
		{
			name = "+",
			number = "2",
			port = "P",
			type = "input",
		},
		{
			name = "OUT",
			number = "3",
			port = "OUT",
			type = "output",
		},
	},
	prefix = "U",
	properties = {},
	representations = {
		{
			file = "symbol.dia",
			name = "symbol",
		},
	},
}
