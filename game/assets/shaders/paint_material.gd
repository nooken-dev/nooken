extends ShaderMaterial
## A shared paint can switch shader features without rewriting shader code
## while the renderer is compiling it. Strength changes only touch uniforms.

class Features:
	signal changed

static var _features := Features.new()
static var _defines := ""
static var _variants: Dictionary[Shader, Dictionary] = {}
static var _sources: Dictionary[Shader, Shader] = {}
var _source: Shader


func _init(source: Shader = null) -> void:
	# Resource.duplicate() constructs an empty material before copying fields.
	if source: bind_source(source)


func bind_source(source: Shader) -> void:
	_source = source
	if not _features.changed.is_connected(_select):
		_features.changed.connect(_select)
	_select()


static func original(variant: Shader) -> Shader:
	return _sources.get(variant, variant)


static func select_features(defines: String) -> void:
	if defines == _defines: return
	_defines = defines
	_features.changed.emit()


func _select() -> void:
	if _defines.is_empty():
		shader = _source
		return
	if not _variants.has(_source): _variants[_source] = {}
	var variants: Dictionary = _variants[_source]
	if not variants.has(_defines):
		var variant := Shader.new()
		variant.code = _defines + _source.code
		variants[_defines] = variant
		_sources[variant] = _source
	shader = variants[_defines]
