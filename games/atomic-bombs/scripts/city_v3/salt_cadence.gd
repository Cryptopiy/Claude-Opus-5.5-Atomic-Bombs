extends RefCounted
## Pure art cues. No simulation, environmental input or camera-distance logic.
## 8-bit place code is shared verbatim by mesh vertices, audio, floor contacts
## and the survey. A seek never needs a previous pose or random state.
static func code(p:Vector3)->int:
	return posmod(roundi(p.x*10.)*37+roundi(-p.z*10.)*67+75,256)
static func band(tag:int)->int:
	return tag>>6
static func start(tag:int)->float:
	return 13.40+float(tag%64)*.045
static func state(tag:int,t:float)->Vector4:
	var step:=band(tag)
	var age:=t-start(tag)
	var gl:=smoothstep(.0,.37,age) if step>0 else 0.
	var primary:=smoothstep(.04,1.67,age) if step>1 else 0.
	var late:=smoothstep(.55,2.38,age) if step==3 else 0.
	var fallen:=smoothstep(.58,1.94,age) if step>0 else 0.
	return Vector4(gl,primary,late,fallen)

# The front lintel is the only full-width obstruction. Its normal lower edge
# is 3.01 m (3.27 centre, .52 thick). A rear pedestrian escape stays open.
static func clear_height(tag:int,t:float)->float:
	return 3.01-(2.16*smoothstep(.45,1.55,t-start(tag)) if band(tag)==3 else .0)

static func blocked(tag:int,t:float)->bool:
	return clear_height(tag,t)<=1.79
