-- Make the rigeda library of switchcap (rigeda/library): exactly the parts the switched capacitor analysis
-- understands, so that a schematic made from it is one switchcap can analyse:
--   C      capacitor (VALUE, IC)
--   SW     switch, closed in the clock phases of PHASE ("1", "2" or a list "1,3")
--   OPAMP  ideal op-amp: its - input is a virtual ground held by its output; + to ground (or to the input)
--   VIN    the input: its + pin is the input node, its - pin goes to ground; TRAN its waveform in a transient
--   GND    ground: its net is the ground net 0
--   SCAC   the AC analysis: its output net, the clock, the sweep (a directive, no pins)
--   SCTRAN the transient analysis: the clock, the clock periods to run, the nets to keep (a directive, no pins)
-- The plugin (rigeda/plugin) reads them. library.lua, the library's code, is written by hand and stays.
-- Run from this folder with Lua 5.3: lua makelib.lua [rigeda folder] (default: ../../rigeda, rigeda beside
-- switchcap). It uses rigeda's tools/symbols.lua to draw the symbols.
local RIGEDA = arg and arg[1] or "../../rigeda"
package.path = RIGEDA.."/src/?.lua;"..RIGEDA.."/src/?/init.lua;"..RIGEDA.."/tools/?.lua;"..package.path
require("submodsearcher")
local files = require("rigeda.files")
local data = require("rigeda.data")
local symbols = require("symbols")

local LIB = "library"

-- The drawings are written with y growing downwards (pin 1 at the top is (0,-40)) and turned to lua-gl's y upwards
local function vpins(n1,n2,inner)
	inner = inner or 20
	return {{name = n1,0,-inner,0,-40},{name = n2,0,inner,0,40}}
end

local comps = {
	C = {
		description = "Capacitor (switched capacitor library)",
		prefix = "C",
		pins = {{number = "1",name = "1",port = "1",type = "passive"},{number = "2",name = "2",port = "2",type = "passive"}},
		properties = {
			{name = "VALUE",default = "1p",visible = true,description = "Capacitance (1p, 0.5p, 100f, 2e-12)"},
			{name = "IC",default = "",description = "Initial voltage"},
		},
		symbol = {
			lines = {{-15,-4,15,-4},{-15,4,15,4}},
			pins = vpins("1","2",4),
			texts = {{18,-4,"$(ref)"},{18,12,"$(VALUE)"}},
		},
	},
	SW = {
		description = "Switch: closed in the clock phases of PHASE (1, 2, or a list such as 1,3), open in the others",
		prefix = "S",
		pins = {{number = "1",name = "1",port = "1",type = "passive"},{number = "2",name = "2",port = "2",type = "passive"}},
		properties = {
			{name = "PHASE",default = "1",visible = true,description = "The clock phases it is closed in"},
		},
		symbol = {
			lines = {{0,14,-11,-12}},
			ellipses = {{-2,-16,2,-12},{-2,12,2,16}},
			pins = {{name = "1",0,-16,0,-40},{name = "2",0,16,0,40}},
			texts = {{10,-4,"$(ref)"},{10,12,"φ$(PHASE)"}},
		},
	},
	OPAMP = {
		description = "Ideal op-amp: its - input is a virtual ground held by its output; + goes to ground",
		prefix = "U",
		pins = {
			{number = "1",name = "-",port = "N",type = "input"},
			{number = "2",name = "+",port = "P",type = "input"},
			{number = "3",name = "OUT",port = "OUT",type = "output"},
		},
		properties = {},
		symbol = {
			polys = {{-20,-30,-20,30,30,0,-20,-30}},
			lines = {{-15,-10,-9,-10},{-15,10,-9,10},{-12,7,-12,13}},
			pins = {{name = "N",-20,-10,-40,-10},{name = "P",-20,10,-40,10},{name = "OUT",30,0,40,0}},
			texts = {{4,-24,"$(ref)"}},
		},
	},
	VIN = {
		description = "The input of the analysis: its + pin is the input node (the test tone of the AC analysis, the "..
			"TRAN waveform of the transient), its - pin goes to ground",
		prefix = "V",
		pins = {{number = "1",name = "+",port = "P",type = "passive"},{number = "2",name = "-",port = "N",type = "passive"}},
		properties = {
			{name = "TRAN",default = "",visible = true,description = "The waveform in a transient: a value (DC), "..
				"SIN(VO VA FREQ TD THETA PHASE), PULSE(V1 V2 TD TR TF PW PER), PWL(T1 V1 T2 V2 ...), "..
				"EXP(V1 V2 TD1 TAU1 TD2 TAU2), or a Lua expression of t (seconds; clock periods without FS) such as "..
				"0.5*sin(2*pi*1e3*t). Empty: a 1 V step at t = 0"},
		},
		symbol = {
			ellipses = {{-20,-20,20,20}},
			lines = {{-4,-10,4,-10},{0,-14,0,-6},{-4,10,4,10}},
			pins = vpins("P","N"),
			texts = {{26,-4,"$(ref)"},{26,12,"$(TRAN)"}},
		},
	},
	GND = {
		description = "Ground: its net is the ground net 0 (library.lua)",
		prefix = "#GND",
		pins = {{number = "1",name = "GND",port = "G",type = "power"}},
		properties = {},
		symbol = {
			lines = {{-15,10,15,10},{-10,15,10,15},{-5,20,5,20}},
			pins = {{name = "G",0,10,0,0}},
		},
	},
	SCTRAN = {
		description = "Switched capacitor transient analysis: the clock, the clock periods to run and the nets to keep",
		prefix = "#SC",
		pins = {},
		properties = {
			{name = "FS",default = "",visible = true,
				description = "Clock frequency in Hz (empty: the time is in clock periods)"},
			{name = "PERIODS",default = "100",visible = true,description = "Clock periods to run"},
			{name = "NETS",default = "",description = "The nets to keep, separated by commas or spaces (empty: all)"},
			{name = "PHASE",default = "",description = "Show the nets as they are in this clock phase only, held "..
				"through the clock period (a sampled output; empty: every phase)"},
		},
		symbol = {
			rects = {{0,-6,8,2}},
			texts = {{12,0,"SC TRAN  $(PERIODS) periods"},{12,16,"fs: $(FS)"}},
		},
	},
	SCAC = {
		description = "Switched capacitor AC analysis: the output net, the clock and the sweep",
		prefix = "#SC",
		pins = {},
		properties = {
			{name = "OUT",default = "out",visible = true,description = "The output net"},
			{name = "FS",default = "",visible = true,
				description = "Clock frequency in Hz (empty: the frequencies are given as f/fs)"},
			{name = "FSTART",default = "0.001",description = "First frequency, as f/fs (below 0.5)"},
			{name = "FSTOP",default = "0.5",description = "Last frequency, as f/fs (0.5 at most)"},
			{name = "PPD",default = "20",description = "Points per decade"},
			{name = "FREQS",default = "",
				description = "More frequencies to measure, as f/fs, such as 0.4 (the sweep's are fs/integer)"},
			{name = "NSETTLE",default = "1000",description = "Clock states to let the circuit settle before measuring"},
			{name = "PHASE",default = "1",description = "The clock phase the output (and the input) is read in, "..
				"once per clock period"},
		},
		symbol = {
			rects = {{0,-6,8,2}},
			texts = {{12,0,"SC AC  out: $(OUT)"},{12,16,"fs: $(FS)"}},
		},
	},
}

-- Negate the y coordinates of a spec
local function flipY(spec)
	local out = {}
	local function points(list,yIndexes)
		local res = {}
		for _,t in ipairs(list) do
			local n = {}
			for k,v in pairs(t) do n[k] = v end
			for _,i in ipairs(yIndexes) do n[i] = -n[i] end
			res[#res + 1] = n
		end
		return res
	end
	for k,list in pairs(spec) do
		if k == "polys" then
			out[k] = {}
			for _,p in ipairs(list) do
				local n = {}
				for i = 1,#p do n[i] = i % 2 == 0 and -p[i] or p[i] end
				out[k][#out[k] + 1] = n
			end
		elseif k == "texts" or k == "labels" then
			out[k] = points(list,{2})
		else
			out[k] = points(list,{2,4})
		end
	end
	return out
end

-- The blocking rectangle of a symbol: the box of its shapes and pins
local function blocking(spec)
	local xmin,ymin,xmax,ymax
	local function add(x,y)
		xmin,xmax = math.min(xmin or x,x),math.max(xmax or x,x)
		ymin,ymax = math.min(ymin or y,y),math.max(ymax or y,y)
	end
	for _,k in ipairs{"rects","ellipses","lines","pins"} do
		for _,r in ipairs(spec[k] or {}) do add(r[1],r[2]) add(r[3],r[4]) end
	end
	for _,p in ipairs(spec.polys or {}) do
		for i = 1,#p-1,2 do add(p[i],p[i+1]) end
	end
	if not xmin or xmin == xmax or ymin == ymax then return nil end
	return {xmin,ymin,xmax,ymax}
end

assert(files.mkdirs(LIB))
for _,d in ipairs(files.list(LIB,"directory")) do
	files.removeTree(LIB.."/"..d)
end
local names = {}
for name in pairs(comps) do names[#names + 1] = name end
table.sort(names)
for _,name in ipairs(names) do
	local c = comps[name]
	local dir = LIB.."/"..name
	assert(files.mkdirs(dir))
	local manifest = {representations = {{name = "symbol",file = "symbol.dia"}},default = "symbol"}
	for k,v in pairs(c) do
		if k ~= "symbol" then manifest[k] = v end
	end
	assert(data.save(dir.."/component.lua",manifest,"rigeda component (rigeda library format)"))
	local box = blocking(c.symbol)
	if box then c.symbol.blocking = {box} end
	symbols.write(dir.."/symbol.dia",flipY(c.symbol))
end
print("Made "..LIB..": "..table.concat(names," "))
