-- To test the switch cap simulator frequency response function for the simple circuit below:

--[[
              (1)           (2)
	Vin o-----/ -----*------/ ----*--*-----o Vout
					 |			  |	 |
					 =	C1   	  |	 = C2
					 |			  |	 |
					 V			  |	 V
			  (2)			(1)	  |
	Vin o-----/ -----*------/ ----
					 |				
					 =	C3   		
					 |				
					 V				
	In both state 1 and 2 the circuit looks like:

	Vin o------------* N1         
					 |			
					 =			
					 |				
					 V				
	
	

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
		{name="C3",n1="N2",n2="G",val=10e-12},
		{name="C2",n1="N2",n2="G",val=100e-12}
	},
	-- State 2
	{
		{name="C3",n1="N1",n2="G",val=10e-12},
		{name="C1",n1="N2",n2="G",val=10e-12},
		{name="C2",n1="N2",n2="G",val=100e-12}
	}
}

k = 0.1
-- Now lets create the node voltage table
nodeV = {
	["N1"] = function(stateNum,vnodes,n)
		return 0--+math.cos(2*math.pi*k*n)	
	end,
	["G"] = function(stateNum,vnodes,n)
		return 0	-- Ground connection
	end
}

-- Vout which is voltage on C2 should basically follow the series:
-- 0, 0.091, 0.091, 0.1736, 0.1736, 0.2487, 0.2487, 0.317, 0.317, 0.379, 0.379, ...

sc = require("switchcap")
--[[
data = require("stat.data")
plot = require("lua-plot")
vout = sc.sim(states,nodeV,200)
y = {}
local vore = vout.C2[101]*math.cos(2*math.pi*k)
local voim = vout.C2[101]*math.sin(2*math.pi*k)
for i = 102,#vout.C2 do
	vore = data.arMeanS(vore,i-101,vout.C2[i]*math.cos(2*math.pi*k*i))
	voim = data.arMeanS(voim,i-101,vout.C2[i]*math.sin(2*math.pi*k*i))
end
voim = voim*-2
vore = 2*vore

-- Print the vout voltages
for k,v in pairs(vout.C2) do
	y[#y+1] = v
	print(k,v)
end

print("MAG=",math.sqrt(vore^2+voim^2))

p = plot.plot({})
p:AddSeries(y,nil,{DS_MODE="MARKSTEM",DS_MARKSTYLE="CIRCLE",DS_MARKSIZE=3})

p:Show()

io.read()
]]

vout,vin = sc.freqResp(states,nodeV,"N1","N2",100,0.001,0.5,10,1,function(msg) print(msg) end)
Ci = 10e-12
Cf = 100e-12
tf = function(z)
	return Ci/((Cf+Ci)*z-Cf)
end
require("complex")
-- Print the vout voltages
for k,v in pairs(vout) do
	res = tf(math.exp(math.i*2*math.pi*v[1]))
	simMag = math.sqrt((v[2]^2+v[3]^2)/(vin[k][2]^2+vin[k][3]^2))
	calMag = math.sqrt(res:real()^2+res:imag()^2)
	print(k,v[1],v[2],v[3],res:real(),res:imag(),simMag,calMag)
end


