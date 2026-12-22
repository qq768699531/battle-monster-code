extends RefCounted
## 每次转移先在存档目录保留随机请求凭据。断网重试时只允许原设备、原槽继续领取。
## 服务器确认上传后才删本地。下载写盘后改用 finish 凭据，重试只补确认，不重复写盘。

const Story = preload("res://game/field/runtime/story_runtime/story.gd")
const IslandId = preload("res://game/prime/network/island_id/island_id.gd")

enum Outcome {
	READ_FAILED, KEY_WRITE_FAILED, KEY_INVALID, FORMAT_ERROR,
	FINISH_FAILED, NOT_FOUND, CONFLICT, TRANSFER_FAILED,
	FINISH_RETRIED, DOWNLOAD_DONE, SLOT_CHANGED, RECEIPT_FAILED,
	DELETE_FAILED, UPLOAD_DONE, INVALID_SAVE, VALIDATION_FAILED,
	WRITE_FAILED, BLOCKED,
}

var slot: int
var identifier: String
var operation := ""
var key := ""
var _path: String
var _finish_path: String
var _claim_path: String
var _writing_path: String
var _original: Dictionary
var _store: RefCounted
var _retry_finish := false
var _receipt: String


## 删除槽位前把编号留到玩家关闭成功对话框，避免中途退出后找不到编号。
static func receipt_path(directory: String, server: String) -> String:
	return directory.path_join("cloud-" + server.sha256_text().left(16) + ".receipt")


static func pending_id(directory: String, server: String) -> String:
	var path := receipt_path(directory, server)
	if FileAccess.file_exists(path):
		var id := FileAccess.get_file_as_string(path)
		if IslandId.is_valid(id):
			return id
	return ""


func begin(store: RefCounted, server: String, target: int, id: String, upload: bool) -> Dictionary:
	slot = target
	identifier = id
	_store = store
	_original = store.load_slot(slot)
	if not IslandId.is_valid(id) or _original.status == "error" or \
			(upload and (_original.status != "ready" or _original.progress.get("networkId") != id)):
		return _done(Outcome.READ_FAILED)
	_receipt = receipt_path(store.directory, server)
	var base: String = store.directory.path_join("cloud-" + server.sha256_text().left(16) + "-" + id)
	_finish_path = base + ".finish"
	_claim_path = base + "-" + str(slot) + ".claim"
	_writing_path = base + ".writing"
	_retry_finish = FileAccess.file_exists(_finish_path)
	if not _retry_finish and FileAccess.file_exists(_writing_path):
		var intent: Variant = JSON.parse_string(FileAccess.get_file_as_string(_writing_path))
		if not intent is Dictionary or not intent.get("key") is String or not intent.get("before") is String or not intent.get("after") is String:
			return _done(Outcome.KEY_INVALID)
		if intent.get("slot") != slot or upload:
			return _done(Outcome.SLOT_CHANGED)
		key = intent.key
		if key.length() != 32 or not key.is_valid_hex_number(false) or not FileAccess.file_exists(_claim_path) or FileAccess.get_file_as_string(_claim_path) != key:
			return _done(Outcome.KEY_INVALID)
		var current := _snapshot(_original)
		if current == intent.after:
			_retry_finish = true
			return _prepare_finish()
		if current != intent.before:
			return _done(Outcome.SLOT_CHANGED)
		# 尚未写入时继续使用原凭据；保留意图，防止再次中断后误覆盖。
	if _retry_finish:
		_path = _finish_path
		operation = "finish"
	else:
		operation = "upload" if upload else "claim"
		_path = base + "-" + str(slot) + "." + operation
	if not FileAccess.file_exists(_path):
		var file := FileAccess.open(_path, FileAccess.WRITE)
		if file == null:
			return _done(Outcome.KEY_WRITE_FAILED)
		file.store_string(Crypto.new().generate_random_bytes(16).hex_encode())
		file.close()
	key = FileAccess.get_file_as_string(_path)
	if key.length() != 32 or not key.is_valid_hex_number(false):
		return _done(Outcome.KEY_INVALID)
	var body := {"id": id, "key": key}
	if operation == "upload":
		body.data = _original.progress
		var decoded: Variant = JSON.parse_string(JSON.stringify(body.data))
		if not decoded is Dictionary or not _store._same_progress(Story.normalize_integer_types(decoded), body.data) or \
				not Story.downloaded_progress({"data": decoded}, slot, identifier) is Dictionary:
			return _done(Outcome.FORMAT_ERROR)
	return {"operation": operation, "body": body}


func receive(status: int, payload: Variant) -> Dictionary:
	if status != 200 or not payload is Dictionary or payload.get("id") != identifier or \
			payload.get("key") != key or (operation != "claim" and payload.get("action") != operation):
		if operation == "finish":
			return _done(Outcome.FINISH_FAILED)
		if status in [400, 404, 409] and not FileAccess.file_exists(_writing_path):
			DirAccess.remove_absolute(_path)
		if status == 404:
			return _done(Outcome.NOT_FOUND)
		if status == 409:
			return _done(Outcome.CONFLICT)
		return _done(Outcome.TRANSFER_FAILED)
	if operation == "finish":
		if FileAccess.file_exists(_writing_path) and DirAccess.remove_absolute(_writing_path) != OK:
			return _done(Outcome.FINISH_FAILED)
		if DirAccess.remove_absolute(_path) != OK:
			return _done(Outcome.FINISH_FAILED)
		return _done(Outcome.FINISH_RETRIED if _retry_finish else Outcome.DOWNLOAD_DONE)
	var current: Dictionary = _store.load_slot(slot)
	if current.status != _original.status or (current.status == "ready" and current.progress != _original.progress):
		return _done(Outcome.SLOT_CHANGED)
	if operation == "upload":
		var receipt := FileAccess.open(_receipt, FileAccess.WRITE)
		if receipt == null or not receipt.store_string(identifier):
			return _done(Outcome.RECEIPT_FAILED, identifier)
		receipt.close()
		if _store.delete_slot(slot) != OK:
			return _done(Outcome.DELETE_FAILED, identifier)
		DirAccess.remove_absolute(_path)
		return _done(Outcome.UPLOAD_DONE, identifier)
	var data: Variant = payload.get("data")
	if not data is Dictionary or data.get("networkId") != identifier or Story.normalize_integer_types(data.get("slot")) not in [0, 1]:
		return _done(Outcome.INVALID_SAVE)
	var progress: Variant = Story.downloaded_progress({"data": data}, int(data.slot), identifier)
	if not progress is Dictionary:
		return _done(Outcome.VALIDATION_FAILED)
	progress.slot = slot
	if not _record_write(progress):
		return _done(Outcome.KEY_WRITE_FAILED)
	if _store.save(slot, progress) != OK:
		return _done(Outcome.WRITE_FAILED)
	return _prepare_finish()


## 在目标槽写入之前原子发布意图。只记录目标槽和内容摘要，不复制整份玩家存档。
static func _snapshot(saved: Dictionary) -> String:
	if saved.status == "empty":
		return "empty"
	return JSON.stringify(saved.progress, "", true, true).sha256_text()


func _record_write(progress: Dictionary) -> bool:
	var data := JSON.stringify({"slot": slot, "key": key, "before": _snapshot(_original),
		"after": _snapshot({"status": "ready", "progress": progress})})
	if FileAccess.file_exists(_writing_path):
		return FileAccess.get_file_as_string(_writing_path) == data
	var pending := _writing_path + ".tmp"
	var file := FileAccess.open(pending, FileAccess.WRITE)
	if file == null:
		return false
	var written := file.store_string(data)
	file.close()
	return written and FileAccess.get_file_as_string(pending) == data and \
		DirAccess.rename_absolute(pending, _writing_path) == OK


## 只有 finish 凭据已就位才允许确认。改名失败时保留原键和意图，重启后只补确认。
func _prepare_finish() -> Dictionary:
	if DirAccess.rename_absolute(_claim_path, _finish_path) != OK:
		return _done(Outcome.FINISH_FAILED)
	_path = _finish_path
	DirAccess.remove_absolute(_writing_path)
	operation = "finish"
	return {"operation": operation, "body": {"id": identifier, "key": key}}


func _done(outcome: Outcome, id := "") -> Dictionary:
	operation = ""
	return {"outcome": outcome, "id": id}
