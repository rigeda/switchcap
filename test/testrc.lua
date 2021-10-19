-- To test the switch cap simulator for the simple circuit below:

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
local k = 0.005
nodeV = {
	["N1"] = function(stateNum,vnodes,n)
		return 1+math.sin(2*math.pi*k*n)-- Just a unit step input
	end,
	["G"] = function(stateNum,vnodes,n)
		return 0	-- Ground connection
	end
}

-- Vout which is voltage on C2 should basically follow the series:
-- 0, 0.091, 0.091, 0.1736, 0.1736, 0.2487, 0.2487, 0.317, 0.317, 0.379, 0.379, ...

sc = require("switchcap")
Nsettle = 1000
N = Nsettle+math.floor(10/k)*(#states)
vout,vnodes = sc.sim(states,nodeV,N)
--[[
-- Print the vout voltages
for k,v in pairs(vout.C2) do
	print(k,v)
end
]]
-- Plot the Vout voltages
plot = require("lua-plot")

y = {}

for i = 1,#vout.C2 do
	y[#y+1] = vout.C2[i]
end
--[[
for i = 1,#vnodes do
	y[#y+1] = vnodes[i].N1
end
]]
p = plot.plot({})

--p:AddSeries(y,nil,{DS_MODE="MARK"})
--p:AddSeries(y,nil,{DS_MODE="STEP"})
--p:AddSeries(y,nil,{DS_MODE="MARK",DS_MARKSTYLE="CIRCLE",DS_MARKSIZE=5})
p:AddSeries(y,nil,{DS_MODE="MARKSTEM",DS_MARKSTYLE="CIRCLE",DS_MARKSIZE=3})

p:Show()

-- Now lets calculate the gain and phase of the system at this frequency
data = require("stat.data")

		-- Get the voltage waveforms for inp and out from Nsettle + 1 to N
		local vout = {}
		local vinp = {}
		local stateNum = Nsettle%(#states)+1
		for i = Nsettle+1,N do
			local ind = i-Nsettle
			vout[ind] = vnodes[i]["N2"] 
			vinp[ind] = vnodes[i]["N1"]
			stateNum = stateNum + 1
			if stateNum > #states then
				stateNum = 1
			end
		end
		-- Now we have the input and output discrete sample waveform in vout and vinp arrays
		-- Now lets get the Fourier coefficient for the frequency 2*pi*k
		local vore = vout[1]*math.cos(2*math.pi*k)
		local voim = vout[1]*math.sin(2*math.pi*k)
		local vire = vinp[1]*math.cos(2*math.pi*k)
		local viim = vinp[1]*math.sin(2*math.pi*k)
		local step = #states
		for i = 1+step,#vout,step do
			local n = ((i-1)/step + 1)
			vore = data.arMeanS(vore,n-1,vout[i]*math.cos(2*math.pi*k*n))
			voim = data.arMeanS(voim,n-1,vout[i]*math.sin(2*math.pi*k*n))
			vire = data.arMeanS(vire,n-1,vinp[i]*math.cos(2*math.pi*k*n))
			viim = data.arMeanS(viim,n-1,vinp[i]*math.sin(2*math.pi*k*n))
		end
		voim = voim * (-1)
		viim = viim * (-1)
		-- Multiply with 2 since it is a 2 sided spectrum so take powers from both sides
		v = {k,2*vore,2*voim}
		vin = {k,2*vire,2*viim}

		local simMag = math.sqrt((v[2]^2+v[3]^2)/(vin[2]^2+vin[3]^2))
		local simPhase = 180/math.pi*(math.atan2(v[3],v[2])-math.atan2(vin[3],vin[2]))
		if simPhase > 0 then simPhase = simPhase-360 end
		
		print("MAGNITUDE:",simMag)
		print("PHASE:",simPhase)
-- Compare it to the calculated magnitude and phase:
C1 = 10e-12
C2 = 100e-12
tf = function(z)
	return C1/((C2+C1)*z-C2)
end
require("complex")

res = tf(math.exp(math.i*2*math.pi*k))
calMag = math.sqrt(res:real()^2+res:imag()^2)
calPhase = 180/math.pi*math.atan2(res:imag(),res:real())

print("CALCULATED MAGNITUDE:",calMag)
print("CALCULATED PHASE:",calPhase)


io.read()



