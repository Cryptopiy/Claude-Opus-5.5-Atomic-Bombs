extends RefCounted
## Pure stage clocks, in milliseconds. A slow but advancing layout is not
## a stalled street. These are game states, not the external process guard.
const IDLE:=60000
const WORLD_LIMIT:=180000
const VIEW_LIMIT:=60000
var started:=-1
var moved:=-1
var stamp:=-1
var lifetime:=0

func begin(now:int,world:bool)->void:
	started=now
	moved=now
	stamp=-1
	lifetime=WORLD_LIMIT if world else VIEW_LIMIT

func inspect(now:int,serial:int)->String:
	if started<0:return "not started"
	if now-started>=lifetime:return "stage limit"
	if now-moved>=IDLE:return "no progress"
	if serial!=stamp:
		moved=now
		stamp=serial
	return ""

func age(now:int)->int:
	return maxi(0,now-started)

# Executed on the regular inspection path. No system time, delay or load
# injection: feed example checkpoints to exactly the same state transitions.
func verify()->bool:
	begin(0,true)
	for t:int in [0,2800,19200,39410,55723,65412,69127]:
		if inspect(t,t)!="":return false
	begin(69127,false)
	if age(69127)!=0 or inspect(70611,5)!="" or inspect(126300,8)!="":return false
	if inspect(129127,9)!="stage limit":return false
	begin(0,true)
	if inspect(1,0)!="" or inspect(60000,0)!="" or inspect(60001,0)!="no progress":return false
	begin(0,true)
	for t:int in [0,42000,84000,132000,172000]:
		if inspect(t,t)!="":return false
	return inspect(180000,8)=="stage limit"
