-- rigeda component (rigeda library format)
return {
	default = "symbol",
	description = "The input of the analysis: its + pin is the input node (the test tone of the AC analysis, the TRAN waveform of the transient), its - pin goes to ground",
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
	properties = {
		{
			default = "",
			description = "The waveform in a transient: a value (DC), SIN(VO VA FREQ TD THETA PHASE), PULSE(V1 V2 TD TR TF PW PER), PWL(T1 V1 T2 V2 ...), EXP(V1 V2 TD1 TAU1 TD2 TAU2), or a Lua expression of t (seconds; clock periods without FS) such as 0.5*sin(2*pi*1e3*t). Empty: a 1 V step at t = 0",
			name = "TRAN",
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
