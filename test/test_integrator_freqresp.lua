-- To test the switch cap simulator frequency response function for the simple circuit below:

--[[


										C2
								   -----||----
								  |			  |
              (1)           (2)   |  |\		  |
	Vin o-----/ -----*------/ ----*--*-\	  |
					 |			  	 |  \-----*--o Vout 
					 =	C1   	 	 |  /
					 |			 REF-*+/
					 V			     |/	 

	STATE 1:
	
										C2
								   -----||----
								  |			  |
                                  |  |\		  |
	Vin o------------*            *--*-\	  |
					 |			  	 |  \-----*--o Vout 
					 =	C1   	 	 |  /
					 |			 REF-*+/
					 V			     |/	 
					 
	STATE 2:


										C2
								   -----||----
								  |			  |
                                  |  |\		  |
	Vin o            *------------*--*-\	  |
					 |			  	 |  \-----*--o Vout 
					 =	C1   	 	 |  /
					 |			 REF-*+/
					 V			     |/		
]]

-- First lets define the state connectivities
states = {
	-- State 1
	{
		{name="C1",n1="N1",n2="G",val=10e-12},
		{name="C2",n1="N2",n2="N3",val=100e-12}
	},
	-- State 2
	{
		{name="C1",n1="N2",n2="G",val=10e-12},
		{name="C2",n1="N2",n2="N3",val=100e-12}
	}
}

k = 0.2
-- Now lets create the node voltage table
nodeV = {
	["N1"] = function(stateNum,vnodes,n)
		return 0--+math.cos(2*math.pi*k*n)	
	end,
	["G"] = function(stateNum,vnodes,n)
		return 0	-- Ground connection
	end,
	["N3"] = function(stateNum,vnodes,n)
		return vnodes["N3"]
	end,
	["N2"] = function(stateNum,vnodes,n)
		return 0,"N3"	-- Set its value as 0 through virtual ground controlled by N3
	end
}

-- Vout which is voltage on C2 should basically follow the series:
-- 0, 0.091, 0.091, 0.1736, 0.1736, 0.2487, 0.2487, 0.317, 0.317, 0.379, 0.379, ...

sc = require("switchcap")
--[[
data = require("stat.data")
plot = require("lua-plot")
vout = sc.sim(states,nodeV,50)
y = {}
local vore = vout.C2[1]*math.cos(2*math.pi*k)
local voim = vout.C2[1]*math.sin(2*math.pi*k)
for i = 2,#vout.C2 do
	vore = data.arMeanS(vore,i-1,vout.C2[i]*math.cos(2*math.pi*k*i))
	voim = data.arMeanS(voim,i-1,vout.C2[i]*math.sin(2*math.pi*k*i))
end
voim = voim*-2
vore = 2*vore

-- Print the vout voltages
for k,v in pairs(vout.C2) do
	y[#y+1] = v
	--print(k,v)
end

print("MAG=",math.sqrt(vore^2+voim^2))

p = plot.plot({})
p:AddSeries(y,nil,{DS_MODE="MARK",DS_MARKSTYLE="CIRCLE",DS_MARKSIZE=3})

p:Show()

io.read()
]]

mag,phase = sc.freqResp(states,nodeV,"N1","N3",100,0.001,0.5,10,1,function(msg) print(msg) end)
Ci = 10e-12
Cf = 100e-12
tf = function(z)
	return z/(1-z^2)*Ci/Cf
end
require("complex")


-- Calculate the magnitude and phase to compare
cmag = {}
cphase = {}
for i = 1,#mag do
	res = tf(math.exp(math.i*2*math.pi*mag[i][1]))
	calMag = 20*math.log(math.sqrt(res:real()^2+res:imag()^2),10)
	calPhase = 180/math.pi*math.atan2(res:imag(),res:real())
	mag[i][2] = 20*math.log(mag[i][2],10)
	cmag[#cmag + 1] = {mag[i][1],calMag}
	cphase[#cphase + 1] = {mag[i][1],calPhase}
end

-- Plot the frequency response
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
magPlot:AddSeries(mag)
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


