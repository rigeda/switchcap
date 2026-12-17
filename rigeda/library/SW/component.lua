-- rigeda component (rigeda library format)
return {
	default = "symbol",
	description = "Switch: closed in the clock phases of PHASE (1, 2, or a list such as 1,3), open in the others",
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
	prefix = "S",
	properties = {
		{
			default = "1",
			description = "The clock phases it is closed in",
			name = "PHASE",
			visible = true,
		},
	},
	representations = {
		{
			file = "symbol.dia",
			name = "symbol",
		},
	},
}
