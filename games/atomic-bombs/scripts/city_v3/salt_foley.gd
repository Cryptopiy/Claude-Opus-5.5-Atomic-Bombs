extends Node3D
## Original small foley set. Each sound is attached to a doorway / room.
## Silence, sound onset and choice of take are functions of the same cues
## as the mesh. No live microphone, no reliance on engine particle clocks.
const Beat:=preload("res://scripts/city_v3/salt_cadence.gd")
const Lots:=preload("res://scripts/city_v3/salt_parcels.gd")
const HZ:=24000
const NAMES:=["pane","sign","plaster","tiles","sole"]
const DELAY:=[.112,.551,.82,1.66]
const SEC:=[.84,1.13,1.66,1.83,.21]
const LIMIT:=10
var plan:RefCounted
var voices:Array=[]
var foot:AudioStreamPlayer3D
var takes:Array=[]
var samples:Array=[]
var sorted:Array=[]
var playing:Dictionary={}
var log:Array=[]
var previous:=-99.
var last_clock:=-1.
var prev_eye:=Vector3.INF
var started:=0
var peak:=0
var doors:Array=[]
var bus:="Master"
var pause_outputs:=true
var walked:=0.
var offline:Dictionary={}
var ear:AudioListener3D
var former:AudioListener3D

func _make(index:int)->void:
	var rng:=RandomNumberGenerator.new()
	rng.seed=6659+index*661
	var n:=roundi(SEC[index]*HZ)
	var data:=PackedByteArray()
	data.resize(n*2)
	var stream:=AudioStreamWAV.new()
	var low:=.0
	var high:=.0
	var decay:float=[6.13,4.52,2.38,2.83,18.3][index]
	var pitch:float=[1109.,269.,76.,152.,101.][index]
	var rate:float=[.88,.45,.147,.292,.177][index]
	for j in n:
		var s:=float(j)/HZ
		var noise:=rng.randf_range(-1.,1.)
		low=lerpf(low,noise,rate)
		high=lerpf(high,noise,.88)
		var pulse:=smoothstep(.0,.004,s)*exp(-s*decay)*(1.-smoothstep(.77,1.,float(j)/n))
		var wave:=s*pitch*TAU
		var tint:=low*.61+sin(wave)*.13+sin(wave*1.487)*.097
		if index==0:tint=(high-low)*1.61+sin(wave*1.22)*.16+sin(wave*1.96)*.071
		if index in [2,3]:
			tint+=low*.62+(high-low)*.097*sin(weft(s,index))
			tint*=.43+.64*absf(sin(s*37.18+cos(s*13.4)))
		if index==4:tint=low*.691+sin(wave*(1.-s*.58))*.21
		var gain:=.5+.2*absf(sin(s*29.31+index))
		data.encode_s16(j*2,clampi(roundi(27800.*tint*pulse*gain),-31000,31000))
	stream.mix_rate=HZ
	stream.stereo=false
	stream.format=AudioStreamWAV.FORMAT_16_BITS
	stream.data=data
	takes.append(stream)
	samples.append(data)

func weft(s:float,i:int)->float:
	return s*(36.+float(i)*12.)+cos(s*9.17)

func start(layout:RefCounted)->void:
	plan=layout
	for i in NAMES.size():_make(i)
	for i in LIMIT+1:
		var voice:=AudioStreamPlayer3D.new()
		voice.name="SaltFoley_%02d"%i
		voice.unit_size=8.5
		voice.max_distance=81.
		voice.max_db=-3.3
		voice.panning_strength=1.04
		voice.attenuation_filter_cutoff_hz=7200.
		voice.bus=bus
		add_child(voice)
		if i==LIMIT:foot=voice
		else:voices.append(voice)

func bind_camera(camera:Camera3D,sound:Node)->void:
	if is_instance_valid(ear):return
	var previous_listener:AudioListener3D=sound.get("_audio_listener") if is_instance_valid(sound) else null
	former=previous_listener if previous_listener and previous_listener.is_current() else null
	ear=AudioListener3D.new()
	ear.name="WalkEars"
	camera.add_child(ear)
	ear.make_current()

func unbind_camera()->void:
	if not is_instance_valid(ear):return
	ear.clear_current()
	ear.queue_free()
	ear=null
	if is_instance_valid(former):former.make_current()
	former=null

func output(name_id:String)->void:
	bus=name_id
	for voice in voices:voice.bus=name_id
	foot.bus=name_id

func step(pos:Vector3,distance:float)->void:
	walked+=distance
	if walked<.82:return
	walked=fposmod(walked,.82)
	foot.global_position=pos+Vector3.DOWN*1.38
	foot.stream=takes[4]
	foot.volume_db=linear_to_db(maxf(.0001,Game.comfort.volume*.315))
	foot.play()

func _locations(eye:Vector3)->void:
	if prev_eye.distance_squared_to(eye)<4.:return
	prev_eye=eye
	doors.clear()
	var map:Dictionary=plan.get("parcels").lookup
	var lots:Array=plan.get("parcels").lots
	var key:=Lots.cell(eye)
	for x in range(key.x-2,key.x+3):
		for z in range(key.y-2,key.y+3):
			var k:=Vector2i(x,z)
			if not map.has(k):continue
			for i in map[k]:
				var rec:Dictionary=lots[i]
				var grade:=Beat.band(rec.tag)
				if grade==0:continue
				var offset:=Vector3((-1. if i%2 else 1.)*float(rec.w)*.242,2.32,float(rec.d)*.5)
				var p:Vector3=rec.p+Basis(Vector3.UP,rec.angle)*offset
				var dist:=eye.distance_to(p)
				if dist>81.:continue
				doors.append([dist,int(i),p,Beat.start(rec.tag),grade])
	doors.sort_custom(func(a,b):return a[0]<b[0])

func candidates(eye:Vector3,t:float)->Array:
	var out:Array=[]
	if t<13.39 or t>20.11:return out
	_locations(eye)
	for d in doors:
		for i in (4 if int(d[4])>=2 else 2):
			var u:float=t-d[3]-DELAY[i]
			if u<-.0167 or u>=SEC[i]:continue
			if i==0 and not Game.comfort.ringing:continue
			var key:int=d[1]*8+i
			out.append([key,i,d[2],u])
			if out.size()>=LIMIT:return out
	return out

func mute()->void:
	if playing.is_empty():return
	for voice in voices:voice.stop()
	playing.clear()
	previous=-99.

func mix_live(t:float,eye:Vector3,play:bool,speed:float)->void:
	if not play or t<13.39 or t>20.11:
		mute()
		return
	if t<previous-.0001 or t-previous>.28:mute()
	previous=t
	var current:=candidates(eye,t)
	var wanted:Dictionary={}
	for cue in current:wanted[cue[0]]=true
	for k in playing.keys():
		if not wanted.has(k):
			voices[playing[k]].stop()
			playing.erase(k)
	var used:=playing.values()
	for cue in current:
		var key:int=cue[0]
		if playing.has(key):
			voices[playing[key]].pitch_scale=speed
			continue
		var j:=0
		while j<LIMIT and used.has(j):j+=1
		if j>=LIMIT:break
		var voice:AudioStreamPlayer3D=voices[j]
		voice.global_position=cue[2]
		voice.volume_db=linear_to_db(maxf(.0001,Game.comfort.volume*.561))
		voice.stream=takes[cue[1]]
		voice.pitch_scale=speed
		voice.play(maxf(.0,cue[3]))
		playing[key]=j
		used.append(j)
		started+=1
		if log.size()<256:log.append({"s":t,"id":key,"type":NAMES[cue[1]],"xyz":str(cue[2]),"ear":str(eye)})
	peak=maxi(peak,playing.size())

func offline_frame(lens:Transform3D,frame:float,divisor:int,buf:PackedByteArray)->void:
	# Master and room mixes stay untouched. Street and pedestrian recordings
	# add local cues at exact PCM offsets including 0.1x advances and pans.
	var current:=candidates(lens.origin,frame/60.)
	if current.is_empty():return
	var parts:Array=[]
	for cue in current:
		var dir:=Vector3(cue[2])-lens.origin
		var pan:=clampf(dir.normalized().dot(lens.basis.x),-.946,.946)
		var volume:=.387*minf(1.,8.5/maxf(1.,dir.length()))*(1.-smoothstep(41.,81.,dir.length()))
		parts.append([samples[cue[1]],cue[3]*HZ,volume*sqrt(.5-.5*pan),volume*sqrt(.5+.5*pan)])
	var n:=int(buf.size()/4)
	for i in n:
		var a:=float(buf.decode_s16(i*4))
		var b:=float(buf.decode_s16(i*4+2))
		for cue in parts:
			var j:=roundi(cue[1]+float(i)*.5/divisor)
			var chunk:PackedByteArray=cue[0]
			if j<0 or j*2+2>chunk.size():continue
			var sample:=chunk.decode_s16(j*2)
			a+=sample*float(cue[2])
			b+=sample*float(cue[3])
		buf.encode_s16(i*4,clampi(roundi(a),-32767,32767))
		buf.encode_s16(i*4+2,clampi(roundi(b),-32767,32767))
