extends RefCounted
## Compact circular height profiles on three distant ridges. The projection in
## sky_weather.gdshaderinc uses a different parallax distance for each one.
## Sample the noise on a circle so that sweeps through north have no seam.

const SAMPLES := 8192


static func make() -> ImageTexture:
	var pixels := Image.create_empty(SAMPLES, 1, false, Image.FORMAT_RGBAF)
	var noise := FastNoiseLite.new()
	noise.seed = 934255
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 7
	noise.fractal_gain = .52
	noise.fractal_lacunarity = 2.08
	noise.frequency = 1.
	for i in SAMPLES:
		var az := ((i+.5)/SAMPLES-.5)*TAU
		var axis := Vector2(sin(az),-cos(az))
		var far := noise.get_noise_2dv(axis*3.1+Vector2(7.7,30.4))
		var mid := noise.get_noise_2dv(axis*2.48+Vector2(25.3,1.3))
		var near := noise.get_noise_2dv(axis*1.35+Vector2(7.2,-16.2))
		var basin := absf(axis.x)
		var dip := smoothstep(.02,.58,basin)
		var a := .035 + .030*far + .013*dip
		var b := .023 + .025*mid + .012*dip
		var c := .005 + .019*near + .016*dip
		pixels.set_pixel(i,0,Color(a,b,c,1.))
	return ImageTexture.create_from_image(pixels)
