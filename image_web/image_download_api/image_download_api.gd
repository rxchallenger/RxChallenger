extends HTTPRequest
class_name ImageDownloadAPI

signal res_received
signal req_failed

var image_load_method: String
var valid_types: Dictionary = {
	"image/png": "load_png_from_buffer",
	"image/jpeg": "load_jpg_from_buffer",
	"image/svg+xml": "load_svg_from_buffer",
	"image/webp": "load_webp_from_buffer",
	"image/bmp": "load_bmp_from_buffer"
}


func _ready() -> void:
	# A request without a deadline can stay open forever and keeps the
	# download helper alive with it.
	timeout = 15.0
	request_completed.connect(_on_request_completed)


func download(url: String) -> void:
	var error: Error = request(url)

	if error != OK:
		req_failed.emit()


func _on_request_completed(
	result: int,
	response_code: int,
	headers: PackedStringArray,
	body: PackedByteArray
) -> void:

	var content_type := ""

	for val in headers:

		var lower := val.to_lower()

		if lower.contains("content-type"):

			content_type = lower.split(":")[1]

			content_type = content_type.split(";")[0]

			content_type = content_type.strip_edges()

			break

	image_load_method = valid_types.get(
		content_type,
		""
	)

	# The signal used to be emitted twice, which ran the whole download
	# handler two times for every picture.
	res_received.emit(
		result,
		response_code,
		body,
		image_load_method
	)
