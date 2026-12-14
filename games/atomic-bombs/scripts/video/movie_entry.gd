extends Node
## Godot 4.7 reads the PNG writer's ProjectSettings after the main scene is
## instantiated. Set the format only in this process. The game scene stays the
## same, even when two recordings queue up with different output sizes.

## In parallel mode Movie Maker still advances the fixed sample clock and
## writes a contact strip plus the original WAV. Each high-resolution frame
## is read from the same viewport after drawing. Only private Image instances
## enter the worker pool. Capacity includes conversion and compression space.
const PENDING_BYTES := 512 * 1024 * 1024
const BYTES_PER_PIXEL := 16
const MAX_WORKERS := 4
const CONTACT_SIZE := Vector2i(160, 90)

var _size := Vector2i.ZERO
var _prefix := ""
var _jobs: Array[int] = []
var _capacity := 0
var _frames := 0


func _init() -> void:
	var spec := Args.get_str("movie_size", "").to_lower().split("x")
	if spec.size() != 2 or not spec[0].is_valid_int() or not spec[1].is_valid_int():
		return
	_size = Vector2i(spec[0].to_int(), spec[1].to_int())
	if _size.x <= 0 or _size.y <= 0:
		_size = Vector2i.ZERO
		return
	var writer_size := _size
	if Args.has("parallel_png"):
		var native := Engine.get_write_movie_path()
		if native.get_base_dir().get_file() != "timing" or native.get_extension() != "png":
			return
		_prefix = native.get_base_dir().get_base_dir().path_join(native.get_file().get_basename())
		var image_budget := int(PENDING_BYTES / float(_size.x * _size.y * BYTES_PER_PIXEL))
		var cpu_budget := maxi(1, int(OS.get_processor_count() * 0.5))
		var pool := int(ProjectSettings.get_setting("threading/worker_pool/max_threads", -1))
		if pool > 0:
			cpu_budget = mini(cpu_budget, maxi(1, pool - 2))
		_capacity = mini(MAX_WORKERS, mini(cpu_budget, image_budget))
		writer_size = CONTACT_SIZE
	ProjectSettings.set_setting("display/window/size/viewport_width", writer_size.x)
	ProjectSettings.set_setting("display/window/size/viewport_height", writer_size.y)
	ProjectSettings.set_setting("display/window/stretch/mode", "viewport")


func _enter_tree() -> void:
	if _size == Vector2i.ZERO:
		push_error("MovieFormat requires --movie_size WIDTHxHEIGHT")
		get_tree().quit(2)
		return
	var window := get_tree().root
	window.content_scale_size = _size
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	print("VIDEO FORMAT %dx%d" % [_size.x, _size.y])
	if Args.has("parallel_png"):
		if _prefix.is_empty() or _capacity < 1:
			push_error("Use the launcher for --parallel_png. Large frames need native mode.")
			get_tree().quit(2)
			return
		print("VIDEO PNG workers=%d queue_budget_mib=512" % _capacity)
		RenderingServer.frame_post_draw.connect(_capture)


func _capture() -> void:
	while _jobs.size() >= _capacity:
		_wait_oldest()
	var frame := get_viewport().get_texture().get_image()
	if frame == null or frame.get_size() != _size:
		push_error("Movie viewport does not match the requested frame size")
		get_tree().quit(2)
		return
	if get_viewport().use_hdr_2d:
		frame.convert(Image.FORMAT_RGBA8)
		frame.linear_to_srgb()
	var path := "%s%08d.png" % [_prefix, _frames]
	# The six-worker game pool normally admits only one low-priority task.
	# Use its shared queue with explicit backpressure, keeping two workers
	# available for the game. The watchdog sets OS priority and CPU limits.
	_jobs.append(WorkerThreadPool.add_task(_encode.bind(frame, path), true, "Movie PNG"))
	_frames += 1


static func _encode(frame: Image, path: String) -> void:
	var result := frame.save_png(path)
	if result != OK:
		push_error("Movie PNG write failed at %s (%d)" % [path, result])


func _wait_oldest() -> void:
	if WorkerThreadPool.wait_for_task_completion(_jobs.pop_front()) != OK:
		push_error("Movie PNG encoder did not finish")


func _exit_tree() -> void:
	if RenderingServer.frame_post_draw.is_connected(_capture):
		RenderingServer.frame_post_draw.disconnect(_capture)
		while not _jobs.is_empty():
			_wait_oldest()
		print("VIDEO PNG finished frames=%d" % _frames)
