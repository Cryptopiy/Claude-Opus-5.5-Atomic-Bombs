extends RefCounted
## A walk in the very same map as free movement. Its time is measured in
## game frames. The original, narrower 220729 pose is retained only for QA.
const FIRST:=540
const LAST:=1379
const EYE:=1.642

static func view(route:Dictionary,frame:float,old:=false)->Dictionary:
	var ref:Vector2=route.path[7]
	var at:Vector2=route.aims[7]
	var u:=clampf((frame-FIRST)/float(LAST-FIRST),.0,1.)
	var lane:=ref+Vector2(-3.17-1.11*sin(PI*u),-12.781+32.23*u)
	var approach:=smoothstep(.0,.418,u)
	var leave:=smoothstep(.514,.99,u)
	var track:=at+Vector2(-1.622-2.311*leave,-6.84+7.13*approach+14.631*leave)
	var aim:=track-lane
	var level:=EYE
	var lens:=69.5-.95*approach-4.91*leave
	var height:=3.98+.266*approach-2.32*smoothstep(.35,.753,u)
	var angle:=atan2(TerrainMath.height(track.x,-track.y)+height-TerrainMath.height(lane.x,-lane.y)-.432-level,aim.length())
	if old:
		lane=ref+Vector2(.0,(frame-858.)*(2.17/60.))
		aim=at-ref
		lens=79.
		level=1.566
		angle=atan2(TerrainMath.height(ref.x+aim.x,-ref.y-aim.y)+2.2-TerrainMath.height(ref.x,-ref.y)-1.998,aim.length())
	return {"feet":lane,"yaw":atan2(aim.x,aim.y),"pitch":angle,"level":level,"fov":lens}
