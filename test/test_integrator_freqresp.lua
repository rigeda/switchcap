-- To test the switch cap simulator frequency response function for the simple C1rcuit below:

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
		return vnodes[#vnodes]["N3"]	-- Leave the N3 voltage unchanged by returning what is already calculated by the simulator
	end,
	["N2"] = function(stateNum,vnodes,n)
		return 0,"N3"	-- Set its value as 0 through virtual ground controlled by N3
	end
}

-- Vout which is voltage on C2 should basically follow the series:
-- 0, 0.091, 0.091, 0.1736, 0.1736, 0.2487, 0.2487, 0.317, 0.317, 0.379, 0.379, ...

sc = require("switchcap")


C1 = 10e-12
C2 = 100e-12
--[[
-- If each state is considered a sampling period we have the following transfer function. Here (simMode=2)
tf = function(z)
	return z/(1-z^2)*C1/C2
end
-- Note in this case the sampling frequency effectively becomes fs/2 since we are sampling after 2 states so we will 
-- simulate to fs/4 i.e. k = (fs/4)/fs = 0.25
mag,phase = sc.freqResp(states,nodeV,"N1","N3",100,0.0025,0.25,10,1,function(msg) print(msg) end,{simMode=2})
]]

-- If each state is considered a sampling period we have the following transfer function. Here (simMode=1)
tf = function(z)
	return 1/(1-z)*C1/C2
end

mag,phase = sc.freqResp(states,nodeV,"N1","N3",100,0.001,0.5,10,1,function(msg) print(msg) end,{simMode=1})

require("complex")


-- Calculate the magnitude and phase to compare
cmag = {}
cphase = {}
print("COMPARISON:")
for i = 1,#mag do
	res = tf(math.exp(math.i*2*math.pi*mag[i][1]))
	calMag = 20*math.log(math.sqrt(res:real()^2+res:imag()^2),10)
	calPhase = 180/math.pi*math.atan2(res:imag(),res:real())
	mag[i][2] = 20*math.log(mag[i][2],10)
	cmag[#cmag + 1] = {mag[i][1],calMag}
	cphase[#cphase + 1] = {mag[i][1],calPhase}
	print(mag[i][1],calMag,calPhase,mag[i][2],phase[i][2])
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


