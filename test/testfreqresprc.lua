-- To test the switch cap simulator frequency response function for the simple C1rcuit below:

--[[
              (1)           (2)
	Vin o-----/ -----*------/ -------*-----o Vout
					 |				 |
					 =	C1   		 = C2
					 |				 |
					 V				 V
	
	In state 1 we have:

	Vin o------------* N1         N2 *-----o Vout
					 |				 |
					 =				 =
					 |				 |
					 V				 V
	
	In state 2 we have:

	Vin o         N2 *---------------*-----o Vout
					 |				 |
					 =				 =
					 |				 |
					 V				 V
]]

-- First lets define the state connectivities
states = {
	-- State 1
	{
		{name="C1",n1="N1",n2="G",val=10e-12},
		--{name="C2",n1="G",n2="N2",val=100e-12}	-- This should just give the output result in negative form
		{name="C2",n1="N2",n2="G",val=100e-12}
	},
	-- State 2
	{
		{name="C1",n1="N2",n2="G",val=10e-12},
		--{name="C2",n1="G",n2="N2",val=100e-12}	-- This should just give the output result in negative form
		{name="C2",n1="N2",n2="G",val=100e-12}
	}
}

-- Now lets create the node voltage table
nodeV = {
	["N1"] = function(stateNum,vnodes,n)
		return 1	-- Just a unit step input
	end,
	["G"] = function(stateNum,vnodes,n)
		return 0	-- Ground connection
	end
}
-- Vout which is voltage on C2 should basically follow the series:
-- 0, 0.091, 0.091, 0.1736, 0.1736, 0.2487, 0.2487, 0.317, 0.317, 0.379, 0.379, ...

sc = require("switchcap")
vout = sc.sim(states,nodeV,20)

-- Print the vout voltages
for k,v in pairs(vout.C2) do
	print(k,v)
end

mag,phase = sc.freqResp(states,nodeV,"N1","N2",200,0.001,0.5,10,1,function(msg) print(msg) end)
C1 = 10e-12
C2 = 100e-12
tf = function(z)
	return C1/((C2+C1)*z-C2)
end
require("complex")

pole=1/(2*math.pi)*math.log(C2/(C2+C1))
print("Calculated Pole location: "..pole)

-- Calculate the magnitude and phase to compare
cmag = {}
cphase = {}
for i = 1,#mag do
	res = tf(math.exp(math.i*2*math.pi*mag[i][1]))
	calMag = 20*math.log(math.sqrt(res:real()^2+res:imag()^2),10)
	calPhase = 180/math.pi*math.atan2(res:imag(),res:real())
	if mag[i][2] == 0 then
		mag[i][2] = 1e-9
	end
	mag[i][2] = 20*math.log(mag[i][2],10)
	cmag[#cmag + 1] = {mag[i][1],calMag}
	cphase[#cphase + 1] = {mag[i][1],calPhase}
end
require("LuaMath")
-- Plot the frequency response
print("Create Magnitude and phase plots")
lp = require("lua-plot")
local magPlot = lp.plot {
	TITLE = "Magnitude", 
	size = "HALFxHALF",
	GRID="YES", 
	GRIDLINESTYLE = "DOTTED", 
	AXS_XSCALE="LOG10", 
	--AXS_BOUNDS={fstart, magmin-20,VOUT[#VOUT][1],magmax+20}
}
local phasePlot = lp.plot {
	TITLE = "Phase", 
	size = "HALFxHALF",
	GRID="YES", 
	GRIDLINESTYLE = "DOTTED", 
	AXS_XSCALE="LOG10", 
	--AXS_BOUNDS={fstart, phasemin-10,VOUT[#VOUT][1],phasemax+10}
}
print("Add data to magnitude plot")
magPlot:AddSeries(mag)
print("Add data to phase plot")
phasePlot:AddSeries(phase)

magPlot:Show()
phasePlot:Show()

local cmagPlot = lp.plot {
	TITLE = "Calculated Magnitude", 
	size = "HALFxHALF",
	GRID="YES", 
	GRIDLINESTYLE = "DOTTED", 
	AXS_XSCALE="LOG10", 
	--AXS_BOUNDS={fstart, magmin-20,VOUT[#VOUT][1],magmax+20}
}
local cphasePlot = lp.plot {
	TITLE = "Calculated Phase", 
	size = "HALFxHALF",
	GRID="YES", 
	GRIDLINESTYLE = "DOTTED", 
	AXS_XSCALE="LOG10", 
	--AXS_BOUNDS={fstart, phasemin-10,VOUT[#VOUT][1],phasemax+10}
}
cmagPlot:AddSeries(cmag)
cphasePlot:AddSeries(cphase)

cmagPlot:Show()
cphasePlot:Show()
print("Press Enter to end...")
io.read()


